import MKTHOTCore
import SwiftUI

struct TopicDetail: View {
    @EnvironmentObject private var model: WorkbenchModel

    let topic: Topic
    let compact: Bool
    let choices: [TopicVisualChoice]
    @Binding var selectedPairIndex: Int?
    @Binding var leftChoice: TopicVisualChoice?
    @Binding var rightChoice: TopicVisualChoice?
    @Binding var judgmentDraft: String
    let onSelectPair: (Int) -> Void
    let onAddPair: () -> Void
    let onEditPair: () -> Void
    let onDeletePair: () -> Void
    let onSaveJudgment: (String, String, TopicPair) -> Bool
    @ObservedObject var drafts: TopicDrafts

    @State private var showingAgentWorkflow = false
    @State private var showingCandidates = false
    @State private var confirmingPairDeletion = false
    @State private var saveFailed = false
    @State private var brainstormSaveFailed = false
    @State private var showingBrainstormEditor = false

    var body: some View {
        VStack(spacing: 0) {
            if !compact { topicHeader }
            controlBar
            comparison
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            saveBar
        }
        .sheet(isPresented: $showingAgentWorkflow) {
            AgentWorkflowView(scope: .topic(topic.id)).environmentObject(model)
        }
        .sheet(isPresented: $showingCandidates) {
            CandidateLibraryView().environmentObject(model)
        }
        .sheet(isPresented: $showingBrainstormEditor) {
            topicBrainstormSheet
        }
        .onAppear { drafts.prepare(topicID: topic.id, text: topic.brainstormMarkdown) }
        .onDisappear {
            flushJudgment()
            brainstormSaveFailed = !drafts.flush(topicID: topic.id)
        }
        .confirmationDialog("删除当前对照及其差异判断？", isPresented: $confirmingPairDeletion, titleVisibility: .visible) {
            Button("删除对照", role: .destructive, action: deleteCurrentPair)
            Button("取消", role: .cancel) {}
        }
    }

    private var topicHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(topic.title).font(model.titleFont(19).bold()).lineLimit(1)
                Text(topic.question)
                    .font(model.bodyFont(11))
                    .foregroundStyle(model.palette.muted)
                    .lineLimit(1)
                    .help(topic.question)
            }
            Spacer(minLength: 8)
            ScrollView(.horizontal) { topicActions }
                .scrollIndicators(.hidden)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 48)
        .background(model.palette.surface)
        .overlay(alignment: .bottom) { Divider().foregroundStyle(model.palette.line) }
    }

    private var topicActions: some View {
        HStack(spacing: 5) {
            Button("添加对照", systemImage: "plus", action: onAddPair)
            Button("Agent 续聊", systemImage: "bubble.left.and.text.bubble.right") {
                flushJudgment()
                showingAgentWorkflow = true
            }
            Button("沉淀候选", systemImage: "archivebox") {
                flushJudgment()
                showingCandidates = true
            }
            if !topic.brainstormMarkdown.isEmpty {
                CandidateDraftButton(
                    title: topic.title + " · 专题结论",
                    bodyMarkdown: topic.brainstormMarkdown,
                    caseIDs: topic.caseIds
                )
            }
        }
        .font(model.monoFont(9))
        .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
    }

    @ViewBuilder
    private var controlBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if compact { topicActions }
                if compact { Divider().frame(height: 20) }
                Button {
                    showingBrainstormEditor = true
                } label: {
                    HStack(spacing: 5) {
                        Label("专题脑暴", systemImage: "lightbulb")
                        Text(brainstormSummary)
                            .frame(maxWidth: compact ? 72 : 180, alignment: .leading)
                            .foregroundStyle(model.palette.muted)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
                .help("查看或编辑专题脑暴")
                if topic.pairs.isEmpty {
                    Text("还没有对照")
                        .font(model.monoFont(9))
                        .foregroundStyle(model.palette.muted)
                } else {
                    ForEach(Array(topic.pairs.enumerated()), id: \.offset) { index, _ in
                        Button("对照 \(index + 1)") {
                            flushJudgment()
                            onSelectPair(index)
                        }
                            .buttonStyle(ReaderToolbarButtonStyle(
                                active: index == selectedPairIndex,
                                accent: model.palette.royal
                            ))
                    }
                    Button("编辑当前对照", systemImage: "pencil", action: onEditPair)
                        .labelStyle(.iconOnly)
                        .help("编辑当前对照")
                        .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
                    Button("删除当前对照", systemImage: "trash", role: .destructive) { confirmingPairDeletion = true }
                        .labelStyle(.iconOnly)
                        .help("删除当前对照")
                        .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
                }
            }
        }
        .scrollIndicators(.hidden)
        .font(model.monoFont(9))
        .padding(.horizontal, 8)
        .frame(minHeight: 38)
        .background(model.palette.surface)
        .overlay(alignment: .bottom) { Divider().foregroundStyle(model.palette.line) }
    }

    private var comparison: some View {
        GeometryReader { geometry in
            HStack(alignment: .top, spacing: 1) {
                TopicComparisonPanel(marker: "A", choice: leftChoice)
                    .frame(width: max(0, (geometry.size.width - 1) / 2))
                TopicComparisonPanel(marker: "B", choice: rightChoice)
                    .frame(width: max(0, (geometry.size.width - 1) / 2))
            }
        }
        .frame(minHeight: 120, maxHeight: .infinity)
        .layoutPriority(1)
    }

    private var topicBrainstormSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("专题脑暴")
                .font(model.titleFont(22).bold())
            Text("记录跨案例的新问题、补充材料与下一步。修改会在停顿 650ms 后自动保存。")
                .font(model.bodyFont(12))
                .foregroundStyle(model.palette.muted)
            TextField(
                "记录跨案例的新问题、补充材料与下一步",
                text: brainstormBinding,
                axis: .vertical
            )
                .lineLimit(8...16)
                .editorialField(palette: model.palette)
            HStack {
                Text(brainstormSaveFailed ? "保存失败，内容仍保留，可再次完成" : "内容保存在本机私人工作区")
                    .font(model.monoFont(10))
                    .foregroundStyle(brainstormSaveFailed ? model.palette.accent : model.palette.muted)
                Spacer()
                Button("完成") {
                    brainstormSaveFailed = !drafts.flush(topicID: topic.id)
                    if !brainstormSaveFailed { showingBrainstormEditor = false }
                }
                .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
            }
        }
        .padding(20)
        .frame(minWidth: 420, idealWidth: 540, minHeight: 300, idealHeight: 400)
        .background { PaperGrid(palette: model.palette) }
    }

    private var brainstormBinding: Binding<String> {
        Binding(
            get: { drafts.text(for: topic.id, fallback: topic.brainstormMarkdown) },
            set: { newValue in
                brainstormSaveFailed = false
                drafts.update(topicID: topic.id, text: newValue) { text in
                    let saved = model.saveTopicBrainstorm(text, topicID: topic.id)
                    brainstormSaveFailed = !saved
                    return saved
                }
            }
        )
    }

    private var brainstormSummary: String {
        let text = drafts.text(for: topic.id, fallback: topic.brainstormMarkdown)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.split(whereSeparator: { $0.isNewline }).first.map(String.init) ?? "暂无内容"
    }

    @ViewBuilder
    private var saveBar: some View {
        if selectedPairIndex != nil {
            VStack(alignment: .leading, spacing: 8) {
                TextField("写下两案之间最重要的差异判断", text: judgmentBinding, axis: .vertical)
                    .lineLimit(1...3)
                    .editorialField(palette: model.palette)
                HStack {
                    Text(saveStatus)
                        .font(model.monoFont(10)).foregroundStyle(model.palette.muted)
                    Spacer()
                    if !judgmentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        CandidateDraftButton(
                            title: topic.title + " · 对照判断",
                            bodyMarkdown: judgmentDraft,
                            caseIDs: currentPair.map { [$0.a, $0.b] } ?? []
                        )
                        .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
                    }
                    Button("保存差异判断", systemImage: "square.and.arrow.down", action: flushJudgment)
                        .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
                        .accessibilityLabel("保存差异判断")
                        .keyboardShortcut("s", modifiers: .command)
                }
            }
            .padding(8)
            .background(model.palette.surface)
            .overlay(alignment: .top) { Divider().foregroundStyle(model.palette.line) }
        }
    }

    private var currentPair: TopicPair? {
        guard let selectedPairIndex, topic.pairs.indices.contains(selectedPairIndex) else { return nil }
        return topic.pairs[selectedPairIndex]
    }

    private var isJudgmentDirty: Bool {
        currentPair?.judgment != judgmentDraft
    }

    private var saveStatus: String {
        if saveFailed { return "保存失败，修改仍保留，可再次保存" }
        return isJudgmentDirty ? "正在保存本次修改…" : "当前判断已保存"
    }

    // Queue user edits immediately. Programmatic selection changes must never
    // schedule the previous pair's text against a newly selected pair.
    private var judgmentBinding: Binding<String> {
        Binding(get: { judgmentDraft }, set: { text in
            judgmentDraft = text
            scheduleSave(text)
        })
    }

    private func scheduleSave(_ text: String) {
        guard let pair = currentPair else { return }
        guard pair.judgment != text else {
            drafts.discardJudgment(topicID: topic.id, pair: pair.draftKey)
            saveFailed = false
            return
        }
        saveFailed = false
        let topicID = topic.id
        drafts.updateJudgment(topicID: topicID, pair: pair.draftKey, text: text) { text in
            let saved = onSaveJudgment(text, topicID, pair)
            saveFailed = !saved
            return saved
        }
    }

    private func flushJudgment() {
        guard let pair = currentPair, pair.judgment != judgmentDraft else { return }
        saveFailed = !drafts.flushJudgment(topicID: topic.id, pair: pair.draftKey)
    }

    private func deleteCurrentPair() {
        if let pair = currentPair {
            drafts.discardJudgment(topicID: topic.id, pair: pair.draftKey)
        }
        confirmingPairDeletion = false
        onDeletePair()
    }
}
