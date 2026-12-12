import AppKit
import MKTHOTCore
import SwiftUI
import UniformTypeIdentifiers

struct AgentWorkflowView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: WorkbenchModel
    let scope: AgentWorkflowScope

    @State private var title = "外部 Agent 讨论"
    @State private var assetIDs = Set<String>()
    @State private var figureNoteIDs = Set<String>()
    @State private var textHighlightIDs = Set<String>()
    @State private var brainstormIDs = Set<String>()
    @State private var topicBrainstormIDs = Set<String>()
    @State private var pairIDs = Set<String>()
    @State private var preparedRound: AgentRound?
    @State private var showingReview = false
    @State private var exportDocument: MarkdownFileDocument?
    @State private var exportingRound: AgentRound?
    @State private var isExporting = false
    @State private var inlineError: String?

    private var caseIDs: Set<String> {
        switch scope {
        case .caseStudy(let caseID): Set([caseID])
        case .topic(let topicID): Set(model.workspace.topics.first { $0.id == topicID }?.caseIds ?? [])
        }
    }

    private var topicID: String? {
        guard case .topic(let id) = scope else { return nil }
        return id
    }

    private var assets: [AgentAssetOption] {
        model.cases.filter { caseIDs.contains($0.id) }.flatMap { item in
            guard let revision = try? item.anchorRevision() else { return [AgentAssetOption]() }
            return item.visualReferences.map { reference in
                let id = [item.id, revision, reference.asset].joined(separator: "\u{0}")
                return AgentAssetOption(
                    id: id,
                    title: "\(item.title) · \(reference.label)",
                    detail: reference.observation,
                    selection: AgentAssetSelection(caseId: item.id, caseRevision: revision, asset: reference.asset)
                )
            }
        }
    }

    private var figureNotes: [FigureNote] {
        model.workspace.figureNotes.filter { caseIDs.contains($0.caseId) && !$0.withdrawn }
    }

    private var textHighlights: [TextHighlight] {
        model.workspace.textHighlights.filter { caseIDs.contains($0.caseId) && !$0.withdrawn }
    }

    private var brainstorms: [Brainstorm] {
        model.workspace.brainstorms.filter { idea in
            !idea.withdrawn && !caseIDs.isDisjoint(with: idea.caseIds)
        }
    }

    private var topicBrainstorms: [Topic] {
        guard let topicID else { return [] }
        return model.workspace.topics.filter { $0.id == topicID && !$0.brainstormMarkdown.isEmpty }
    }

    private var pairs: [AgentPairOption] {
        let topics: [Topic]
        switch scope {
        case .topic(let topicID):
            topics = model.workspace.topics.filter { $0.id == topicID }
        case .caseStudy(let caseID):
            topics = model.workspace.topics.filter { topic in
                topic.pairs.contains { $0.a == caseID || $0.b == caseID }
            }
        }
        return topics.flatMap { topic in
            topic.pairs.compactMap { pair in
                if case .caseStudy(let caseID) = scope, pair.a != caseID && pair.b != caseID { return nil }
                let a = model.cases.first { $0.id == pair.a }?.title ?? pair.a
                let b = model.cases.first { $0.id == pair.b }?.title ?? pair.b
                let id = [topic.id, pair.a, pair.b, pair.aAsset ?? "", pair.bAsset ?? ""].joined(separator: "\u{0}")
                return AgentPairOption(
                    id: id,
                    title: "\(a) vs \(b)",
                    detail: pair.judgment,
                    selection: AgentTopicPairSelection(
                        topicId: topic.id, a: pair.a, b: pair.b,
                        aAsset: pair.aAsset, bAsset: pair.bAsset)
                )
            }
        }
    }

    private var latestRound: AgentRound? {
        preparedRound
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("外部 Agent 续聊")
                    .font(model.titleFont(24).bold())
                Text("请逐项勾选本轮材料。复制或保存 Markdown 成功后，工作台会保留当时交出的原文。")
                    .font(model.bodyFont(13))
                    .foregroundStyle(.secondary)

                TextField("本轮标题", text: $title)
                    .editorialField(palette: model.palette)

                selectionSection

                if let latestRound {
                    exportedRound(latestRound)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button("关闭", action: dismiss.callAsFunction)
                    .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
                Spacer()
                Button("收回 Agent 讨论结果") { showingReview = true }
                    .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
                Button("预览续聊包", action: generate)
                    .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
                    .disabled([assetIDs, figureNoteIDs, textHighlightIDs, brainstormIDs, topicBrainstormIDs, pairIDs].allSatisfy(\.isEmpty))
            }
            .padding(12)
            .background(.bar)
        }
        .frame(minWidth: 420, idealWidth: 560, minHeight: 320, idealHeight: 450)
        .safeAreaInset(edge: .top, spacing: 0) {
            InlineErrorBanner(message: $inlineError).environmentObject(model)
        }
        .onChange(of: title) { _ in preparedRound = nil }
        .sheet(isPresented: $showingReview) {
            AgentResultsReviewView(scope: scope)
                .environmentObject(model)
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .mkthotMarkdown,
            defaultFilename: "MKTHOT-Agent-续聊包"
        ) { result in
            switch result {
            case .success:
                if let exportingRound, !model.registerAgentRound(exportingRound) {
                    captureModelError("续聊包已保存，但轮次快照未能写入私人工作区。")
                }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    inlineError = "续聊包未能保存。\n" + error.localizedDescription
                }
            }
            exportingRound = nil
        }
    }

    private var selectionSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            selectionGroup("素材引用", items: assets, selected: assetIDs) { toggle($0, in: &assetIDs) }

            selectionGroup("图上批注", items: figureNotes, selected: figureNoteIDs) { toggle($0, in: &figureNoteIDs) } label: {
                ($0.text, "\($0.caseId) · \($0.asset)")
            }
            selectionGroup("正文批注", items: textHighlights, selected: textHighlightIDs) { toggle($0, in: &textHighlightIDs) } label: {
                ($0.comment.isEmpty ? $0.quote : $0.comment, $0.quote)
            }
            selectionGroup("脑暴随想", items: brainstorms, selected: brainstormIDs) { toggle($0, in: &brainstormIDs) } label: {
                ($0.title, $0.bodyMarkdown)
            }
            selectionGroup("专题脑暴", items: topicBrainstorms, selected: topicBrainstormIDs) { toggle($0, in: &topicBrainstormIDs) } label: {
                ($0.title, $0.brainstormMarkdown)
            }
            selectionGroup("对照判断", items: pairs, selected: pairIDs) { toggle($0, in: &pairIDs) }
        }
    }

    private func selectionGroup(
        _ heading: String,
        items: [AgentAssetOption],
        selected: Set<String>,
        toggle: @escaping (String) -> Void
    ) -> some View {
        selectionGroup(heading, items: items, selected: selected, toggle: toggle) { ($0.title, $0.detail) }
    }

    private func selectionGroup(
        _ heading: String,
        items: [AgentPairOption],
        selected: Set<String>,
        toggle: @escaping (String) -> Void
    ) -> some View {
        selectionGroup(heading, items: items, selected: selected, toggle: toggle) { ($0.title, $0.detail) }
    }

    private func selectionGroup<Item: Identifiable>(
        _ heading: String,
        items: [Item],
        selected: Set<String>,
        toggle: @escaping (String) -> Void,
        label: @escaping (Item) -> (String, String)
    ) -> some View where Item.ID == String {
        DisclosureGroup("\(heading)（\(selected.count)/\(items.count)）") {
            if items.isEmpty {
                Text("当前范围没有可选内容")
                    .font(model.bodyFont(12))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(items) { item in
                        let text = label(item)
                        AgentSelectionToggle(
                            title: text.0,
                            detail: text.1,
                            selected: selected.contains(item.id),
                            action: { toggle(item.id) }
                        )
                    }
                }
                .padding(.top, 10)
            }
        }
        .font(model.bodyFont(13))
    }

    private func exportedRound(_ round: AgentRound) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.workspace.agentRounds.contains { $0.id == round.id } ? "本轮快照已记录" : "续聊包已生成")
                .font(model.titleFont(18).bold())
            if !model.workspace.agentRounds.contains(where: { $0.id == round.id }) {
                Text("复制或成功保存 Markdown 文件后，才会把本轮快照写入私人工作区。")
                    .font(model.bodyFont(12))
                    .foregroundStyle(.secondary)
            }
            Text(round.exportedMarkdown)
                .font(model.monoFont(11))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(model.palette.surface)
                .overlay { Rectangle().stroke(model.palette.line) }
            ViewThatFits(in: .horizontal) {
                HStack {
                    Button("复制到剪贴板", action: copyLatest)
                    Button("保存 Markdown 文件", action: exportLatest)
                }
                VStack(alignment: .leading) {
                    Button("复制到剪贴板", action: copyLatest)
                    Button("保存 Markdown 文件", action: exportLatest)
                }
            }
            .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
        }
    }

    private func generate() {
        let selectedAssets = assets.filter { assetIDs.contains($0.id) }
        let selectedFigureNotes = figureNotes.filter { figureNoteIDs.contains($0.id) }
        let selectedTextHighlights = textHighlights.filter { textHighlightIDs.contains($0.id) }
        let selectedBrainstorms = brainstorms.filter { brainstormIDs.contains($0.id) }
        let selectedTopicBrainstorms = topicBrainstorms.filter { topicBrainstormIDs.contains($0.id) }
        let selectedPairs = pairs.filter { pairIDs.contains($0.id) }
        let selection = AgentPackSelection(
            assets: selectedAssets.map(\.selection),
            figureNoteIds: selectedFigureNotes.map(\.id),
            textHighlightIds: selectedTextHighlights.map(\.id),
            brainstormIds: selectedBrainstorms.map(\.id),
            topicBrainstormIds: selectedTopicBrainstorms.map(\.id),
            topicPairs: selectedPairs.map(\.selection)
        )
        let selectedCaseIDs = selectedAssets.map(\.selection.caseId)
            + selectedFigureNotes.map(\.caseId)
            + selectedTextHighlights.map(\.caseId)
            + selectedBrainstorms.flatMap(\.caseIds)
            + selectedTopicBrainstorms.flatMap(\.caseIds)
            + selectedPairs.flatMap { [$0.selection.a, $0.selection.b] }
        let ownerCaseID: String?
        let ownerTopicID: String?
        switch scope {
        case .caseStudy(let id):
            ownerCaseID = id
            ownerTopicID = nil
        case .topic(let id):
            ownerCaseID = nil
            ownerTopicID = id
        }
        preparedRound = model.prepareAgentRound(
            title: title,
            selection: selection,
            ownerCaseID: ownerCaseID,
            ownerTopicID: ownerTopicID,
            sourceCaseIDs: unique(selectedCaseIDs)
        )
        if preparedRound == nil { captureModelError("续聊包未能生成，请核对所选材料。") }
    }

    private func toggle(_ id: String, in selection: inout Set<String>) {
        selection.formSymmetricDifference([id])
        preparedRound = nil
    }

    private func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private func copyLatest() {
        guard let latestRound else { return }
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(latestRound.exportedMarkdown, forType: .string) else {
            inlineError = "续聊包未能复制到剪贴板。"
            return
        }
        if !model.registerAgentRound(latestRound) {
            captureModelError("内容已复制，但轮次快照未能写入私人工作区。")
        }
    }

    private func exportLatest() {
        guard let latestRound else { return }
        exportingRound = latestRound
        exportDocument = MarkdownFileDocument(markdown: latestRound.exportedMarkdown)
        isExporting = true
    }

    private func captureModelError(_ fallback: String) {
        inlineError = model.errorMessage ?? fallback
        model.errorMessage = nil
    }
}
