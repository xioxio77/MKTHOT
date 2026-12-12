import AppKit
import MKTHOTCore
import SwiftUI
import UniformTypeIdentifiers

struct AgentResultsReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: WorkbenchModel
    let scope: AgentWorkflowScope?

    @State private var selectedRoundID: String?
    @State private var importedText = ""
    @State private var renameTitle = ""
    @State private var inlineError: String?
    @FocusState private var renameFieldFocused: Bool

    private var scopedRounds: [AgentRound] {
        guard let scope else { return model.workspace.agentRounds }
        return model.workspace.agentRounds.filter { round in
            switch scope {
            case .caseStudy(let id): round.ownerCaseId == id
            case .topic(let id): round.ownerTopicId == id
            }
        }
    }

    private var legacyRounds: [AgentRound] {
        guard scope != nil else { return [] }
        return model.workspace.agentRounds.filter { $0.ownerCaseId == nil && $0.ownerTopicId == nil }
    }

    private var availableRounds: [AgentRound] { scopedRounds + legacyRounds }

    private var selectedRound: AgentRound? {
        availableRounds.first { $0.id == selectedRoundID }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("收回 Agent 讨论结果")
                    .font(model.titleFont(24).bold())
                Text("粘贴或导入 Agent 的文本回答。内容会拆成独立条目，默认均为“待核”，由你逐条复核。")
                    .font(model.bodyFont(13))
                    .foregroundStyle(.secondary)

                roundSelector

                if let selectedRound {
                    renameSection(selectedRound)
                    snapshotSection(selectedRound)
                    importSection(selectedRound)
                    resultsSection(selectedRound)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "tray")
                            .font(.title)
                        Text("还没有可收回的轮次")
                            .font(model.titleFont(18).bold())
                        Text("先复制或保存一份续聊包，成功交出后才会记录轮次。")
                            .font(model.bodyFont(12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 160)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Spacer()
                Button("完成", action: dismiss.callAsFunction)
                    .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
            }
            .padding(12)
            .background(.bar)
        }
        .frame(minWidth: 420, idealWidth: 560, minHeight: 320, idealHeight: 450)
        .onAppear(perform: selectInitialRound)
        .safeAreaInset(edge: .top, spacing: 0) {
            InlineErrorBanner(message: $inlineError).environmentObject(model)
        }
    }

    private var roundSelector: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("讨论轮次")
                .font(model.monoFont(10).bold())
                .foregroundStyle(.secondary)
            Menu {
                if !scopedRounds.isEmpty {
                    Section(scope == nil ? "全部轮次" : "当前范围") {
                        ForEach(scopedRounds) { round in
                            Button("\(round.title) · \(round.updatedAt)") { select(round) }
                        }
                    }
                }
                if !legacyRounds.isEmpty {
                    Section("历史未归属") {
                        ForEach(legacyRounds) { round in
                            Button("未归属 · \(round.title)") { select(round) }
                        }
                    }
                }
            } label: {
                Text(selectedRound.map(displayTitle) ?? "选择一轮")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .menuStyle(.borderlessButton)
            .disabled(availableRounds.isEmpty)
        }
    }

    private func renameSection(_ round: AgentRound) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("轮次名称")
                .font(model.monoFont(10).bold())
                .foregroundStyle(.secondary)
            ViewThatFits(in: .horizontal) {
                HStack {
                    TextField("轮次名称", text: $renameTitle)
                        .editorialField(palette: model.palette)
                        .focused($renameFieldFocused)
                        .onSubmit { rename(round) }
                    Button("保存名称") { rename(round) }
                }
                VStack(alignment: .leading) {
                    TextField("轮次名称", text: $renameTitle)
                        .editorialField(palette: model.palette)
                        .focused($renameFieldFocused)
                        .onSubmit { rename(round) }
                    Button("保存名称") { rename(round) }
                }
            }
            .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
        }
    }

    private func importSection(_ round: AgentRound) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("待拆条文本")
                .font(model.monoFont(10).bold())
                .foregroundStyle(.secondary)
            TextEditor(text: $importedText)
                .font(model.bodyFont(13))
                .frame(minHeight: 120)
                .overlay { Rectangle().stroke(model.palette.line) }
            ViewThatFits(in: .horizontal) {
                HStack {
                    Button("导入文本文件", action: importFile)
                    Button("拆条并加入本轮") { appendResults(to: round.id) }
                        .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
                }
                VStack(alignment: .leading) {
                    Button("导入文本文件", action: importFile)
                    Button("拆条并加入本轮") { appendResults(to: round.id) }
                        .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
                }
            }
        }
    }

    private func snapshotSection(_ round: AgentRound) -> some View {
        DisclosureGroup("查看当轮 Markdown 快照") {
            Text(round.exportedMarkdown)
                .font(model.monoFont(11))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(model.palette.surface)
                .overlay { Rectangle().stroke(model.palette.line) }
                .padding(.top, 8)
        }
        .font(model.bodyFont(13))
    }

    private func resultsSection(_ round: AgentRound) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("逐条复核（\(round.results.count)）")
                .font(model.titleFont(18).bold())
            if round.results.isEmpty {
                Text("本轮还没有收回的结果。")
                    .font(model.bodyFont(12))
                    .foregroundStyle(.secondary)
            }
            ForEach(round.results) { result in
                VStack(alignment: .leading, spacing: 9) {
                    Text(result.text)
                        .font(model.bodyFont(13))
                        .textSelection(.enabled)
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            statusMenu(result, round: round)
                            Spacer()
                            if result.status == .adopted {
                                candidateButton(result, round: round)
                            }
                        }
                        VStack(alignment: .leading) {
                            statusMenu(result, round: round)
                            if result.status == .adopted {
                                candidateButton(result, round: round)
                            }
                        }
                    }
                }
                .padding(12)
                .background(model.palette.surface)
                .overlay { Rectangle().stroke(model.palette.line) }
            }
        }
    }

    private func statusMenu(_ result: AgentResult, round: AgentRound) -> some View {
        Menu(statusTitle(result.status)) {
            Button("采纳") { setStatus(.adopted, result: result, round: round) }
            Button("待核") { setStatus(.pending, result: result, round: round) }
            Button("驳回") { setStatus(.rejected, result: result, round: round) }
        }
        .accessibilityLabel("复核状态")
        .accessibilityValue(statusTitle(result.status))
    }

    private func candidateButton(_ result: AgentResult, round: AgentRound) -> some View {
        CandidateDraftButton(
            title: "Agent 结论 · \(round.title)",
            bodyMarkdown: result.text,
            caseIDs: sourceCaseIDs(for: round)
        )
    }

    private func selectInitialRound() {
        guard selectedRoundID == nil, let round = scopedRounds.last ?? legacyRounds.last else { return }
        select(round)
    }

    private func select(_ round: AgentRound) {
        selectedRoundID = round.id
        renameTitle = round.title
        importedText = ""
    }

    private func displayTitle(_ round: AgentRound) -> String {
        if round.ownerCaseId == nil && round.ownerTopicId == nil { "未归属 · \(round.title)" }
        else { round.title }
    }

    private func appendResults(to roundID: String) {
        if model.appendAgentResults(importedText, to: roundID) { importedText = "" }
        else { captureModelError("讨论结果未能加入当前轮次。") }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.title = "导入 Agent 讨论结果"
        panel.prompt = "导入"
        panel.allowedContentTypes = [.plainText]
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            importedText = try String(contentsOf: url, encoding: .utf8)
        } catch {
            inlineError = "讨论结果未能读取。\n" + error.localizedDescription
        }
    }

    private func setStatus(_ status: ReviewStatus, result: AgentResult, round: AgentRound) {
        if !model.setAgentResultStatus(status, resultID: result.id, roundID: round.id) {
            captureModelError("复核状态未能保存。")
        }
    }

    private func statusTitle(_ status: ReviewStatus) -> String {
        switch status {
        case .adopted: "采纳"
        case .pending: "待核"
        case .rejected: "驳回"
        }
    }

    private func sourceCaseIDs(for round: AgentRound) -> [String] {
        if let ids = round.sourceCaseIds { return ids }
        return []
    }

    private func rename(_ round: AgentRound) {
        guard model.renameAgentRound(renameTitle, roundID: round.id) else {
            captureModelError("轮次名称未能保存。")
            return
        }
        renameFieldFocused = false
    }

    private func captureModelError(_ fallback: String) {
        inlineError = model.errorMessage ?? fallback
        model.errorMessage = nil
    }
}
