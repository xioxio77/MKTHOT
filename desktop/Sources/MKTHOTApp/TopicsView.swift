import MKTHOTCore
import SwiftUI

struct TopicsView: View {
    @EnvironmentObject private var model: WorkbenchModel

    @State private var selectedPairIndex: Int?
    @State private var leftChoice: TopicVisualChoice?
    @State private var rightChoice: TopicVisualChoice?
    @State private var judgmentDraft = ""
    @State private var creatingTopic = false
    @State private var editingTopic: Topic?
    @State private var pairEditor: PairEditorContext?
    @State private var topicPendingDeletion: Topic?

    private var selectedTopic: Topic? {
        guard let topicID = model.selectedTopicID else { return model.workspace.topics.first }
        return model.workspace.topics.first { $0.id == topicID }
    }

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 850
            let railWidth = min(300, max(200, geometry.size.width * 0.22))
            let compactBarHeight: CGFloat = compact && selectedTopic != nil ? 48 : 0
            ZStack(alignment: .topLeading) {
                detail(compact: compact)
                    .frame(
                        width: compact ? geometry.size.width : geometry.size.width - railWidth,
                        height: compact ? geometry.size.height - compactBarHeight : geometry.size.height
                    )
                    .offset(x: compact ? 0 : railWidth, y: compactBarHeight)

                if compact, selectedTopic != nil {
                    TopicCompactBar(
                        topics: model.workspace.topics,
                        selectedTopic: selectedTopic,
                        onSelect: selectTopic,
                        onCreate: createTopic,
                        onEdit: editTopic,
                        onDelete: requestTopicDeletion
                    )
                    .frame(width: geometry.size.width, height: 48)
                } else if !compact {
                    TopicRail(
                        topics: model.workspace.topics,
                        selectedTopicID: selectedTopic?.id,
                        onSelect: selectTopic,
                        onCreate: createTopic,
                        onEdit: editTopic,
                        onDelete: requestTopicDeletion
                    )
                    .frame(width: railWidth, height: geometry.size.height)
                }
            }
        }
        .background { PaperGrid(palette: model.palette) }
        .sheet(isPresented: $creatingTopic) {
            TopicEditorSheet(topic: nil, onSave: saveTopic).environmentObject(model)
        }
        .sheet(item: $editingTopic) { topic in
            TopicEditorSheet(topic: topic, onSave: saveTopic).environmentObject(model)
        }
        .sheet(item: $pairEditor) { context in
            TopicPairEditorSheet(topic: context.topic, pair: context.pair, onSave: savePair)
                .environmentObject(model)
        }
        .confirmationDialog(
            "删除专题“\(topicPendingDeletion?.title ?? "")”？",
            isPresented: deletionPresented,
            titleVisibility: .visible
        ) {
            Button("删除专题", role: .destructive, action: deletePendingTopic)
            Button("取消", role: .cancel) { topicPendingDeletion = nil }
        } message: {
            Text("专题、对照判断和脑暴备注会从私人工作区移除。")
        }
        .onAppear(perform: synchronizeSelection)
        .onChange(of: model.selectedTopicID) { _ in synchronizeSelection() }
        .onChange(of: model.artworkGeneration) { _ in synchronizeSelection() }
        .onChange(of: selectedPairIndex) { _ in loadPair() }
    }

    @ViewBuilder
    private func detail(compact: Bool) -> some View {
        if let topic = selectedTopic {
            TopicDetail(
                topic: topic,
                compact: compact,
                choices: TopicVisualChoice.choices(caseIDs: topic.caseIds, cases: model.cases),
                selectedPairIndex: $selectedPairIndex,
                leftChoice: $leftChoice,
                rightChoice: $rightChoice,
                judgmentDraft: $judgmentDraft,
                onSelectPair: selectPair,
                onAddPair: addPair,
                onEditPair: editPair,
                onDeletePair: deletePair,
                onSaveJudgment: saveJudgment,
                drafts: model.topicDrafts
            )
        } else {
            TopicFreeComparison(onCreateTopic: createTopic)
        }
    }

    private var deletionPresented: Binding<Bool> {
        Binding(
            get: { topicPendingDeletion != nil },
            set: { if !$0 { topicPendingDeletion = nil } }
        )
    }

    private func selectTopic(_ topicID: String) {
        guard model.flushTopicEdits(), saveJudgmentIfNeeded() else { return }
        model.openTopic(topicID)
    }
    private func createTopic() {
        if model.flushTopicEdits(), saveJudgmentIfNeeded() { creatingTopic = true }
    }
    private func editTopic(_ topic: Topic) {
        guard model.flushTopicEdits(), saveJudgmentIfNeeded() else { return }
        editingTopic = model.workspace.topics.first { $0.id == topic.id }
    }
    private func requestTopicDeletion(_ topic: Topic) {
        if model.flushTopicEdits() { topicPendingDeletion = topic }
    }

    private func deletePendingTopic() {
        guard let topicPendingDeletion else { return }
        _ = model.deleteTopic(topicPendingDeletion.id)
        self.topicPendingDeletion = nil
        synchronizeSelection()
    }

    private func saveTopic(_ topic: Topic) -> Bool {
        let saved = model.saveTopic(topic)
        if saved { synchronizeSelection() }
        return saved
    }

    private func addPair() {
        guard model.flushTopicEdits(), saveJudgmentIfNeeded(), let topic = selectedTopic else { return }
        pairEditor = PairEditorContext(topic: topic, index: nil)
    }

    private func editPair() {
        guard model.flushTopicEdits(), saveJudgmentIfNeeded(), let topic = selectedTopic, let selectedPairIndex,
              topic.pairs.indices.contains(selectedPairIndex) else { return }
        pairEditor = PairEditorContext(topic: topic, index: selectedPairIndex)
    }

    private func savePair(_ pair: TopicPair) -> Bool {
        guard var topic = selectedTopic else { return false }
        let targetIndex = pairEditor?.index
        if let targetIndex, topic.pairs.indices.contains(targetIndex) {
            let duplicate = topic.pairs.enumerated().contains { index, existing in
                index != targetIndex && existing.draftKey == pair.draftKey
            }
            guard !duplicate else {
                model.errorMessage = "这组案例与原图已经存在于当前专题。"
                return false
            }
            topic.pairs[targetIndex] = pair
        } else {
            guard !topic.pairs.contains(where: { $0.draftKey == pair.draftKey }) else {
                model.errorMessage = "这组案例与原图已经存在于当前专题。"
                return false
            }
            topic.pairs.append(pair)
        }
        topic.updatedAt = WorkbenchTime.now()
        let saved = model.saveTopic(topic)
        if saved {
            selectedPairIndex = targetIndex ?? (topic.pairs.count - 1)
            synchronizeSelection()
        }
        return saved
    }

    private func deletePair() {
        guard model.flushTopicEdits(), var topic = selectedTopic, let selectedPairIndex,
              topic.pairs.indices.contains(selectedPairIndex) else { return }
        topic.pairs.remove(at: selectedPairIndex)
        topic.updatedAt = WorkbenchTime.now()
        if model.saveTopic(topic) {
            self.selectedPairIndex = topic.pairs.isEmpty ? nil : min(selectedPairIndex, topic.pairs.count - 1)
            synchronizeSelection()
        }
    }

    private func saveJudgment(_ text: String, topicID: String, pair: TopicPair) -> Bool {
        model.saveJudgment(text, topicID: topicID, pair: pair)
    }

    private func saveJudgmentIfNeeded() -> Bool {
        guard let topic = selectedTopic, let selectedPairIndex,
              topic.pairs.indices.contains(selectedPairIndex),
              topic.pairs[selectedPairIndex].judgment != judgmentDraft else { return true }
        return model.saveJudgment(judgmentDraft, topicID: topic.id, pair: topic.pairs[selectedPairIndex])
    }

    private func selectPair(_ index: Int) {
        guard saveJudgmentIfNeeded() else { return }
        selectedPairIndex = index
    }

    private func synchronizeSelection() {
        guard let topic = selectedTopic else {
            selectedPairIndex = nil
            leftChoice = nil
            rightChoice = nil
            judgmentDraft = ""
            return
        }
        if let index = selectedPairIndex, topic.pairs.indices.contains(index) {
            loadPair()
        } else if topic.pairs.isEmpty {
            selectedPairIndex = nil
            let availableChoices = TopicVisualChoice.choices(caseIDs: topic.caseIds, cases: model.cases)
            leftChoice = availableChoices.first
            rightChoice = availableChoices.first { $0.id != leftChoice?.id }
            judgmentDraft = ""
        } else {
            selectedPairIndex = 0
            loadPair()
        }
    }

    private func loadPair() {
        guard let topic = selectedTopic, let selectedPairIndex,
              topic.pairs.indices.contains(selectedPairIndex) else { return }
        let pair = topic.pairs[selectedPairIndex]
        let availableChoices = TopicVisualChoice.choices(caseIDs: topic.caseIds, cases: model.cases)
        leftChoice = resolveChoice(caseID: pair.a, asset: pair.aAsset, in: availableChoices)
        rightChoice = resolveChoice(caseID: pair.b, asset: pair.bAsset, in: availableChoices)
        judgmentDraft = pair.judgment
    }

    private func resolveChoice(caseID: String, asset: String?, in choices: [TopicVisualChoice]) -> TopicVisualChoice? {
        if let asset { return choices.first { $0.caseID == caseID && $0.asset == asset } }
        return choices.first { $0.caseID == caseID }
    }
}
