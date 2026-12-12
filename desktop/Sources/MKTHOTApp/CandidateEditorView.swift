import MKTHOTCore
import SwiftUI

struct CandidateEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: WorkbenchModel
    @State private var title: String
    @State private var bodyMarkdown: String
    @State private var selectedCaseIDs: Set<String>
    @State private var inlineError: String?

    private let candidateID: String

    init(
        candidate: ObsidianCandidate?,
        suggestedTitle: String = "",
        suggestedBodyMarkdown: String = "",
        suggestedCaseIDs: [String] = []
    ) {
        candidateID = candidate?.id ?? UUID().uuidString
        _title = State(initialValue: candidate?.title ?? suggestedTitle)
        _bodyMarkdown = State(initialValue: candidate?.bodyMarkdown ?? suggestedBodyMarkdown)
        _selectedCaseIDs = State(initialValue: Set(candidate?.caseIds ?? suggestedCaseIDs))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("沉淀候选")
                    .font(model.titleFont(24).weight(.semibold))

                TextField("候选标题", text: $title)
                    .editorialField(palette: model.palette)

                VStack(alignment: .leading, spacing: 7) {
                    Text("Markdown 正文")
                        .font(model.monoFont(10).weight(.bold))
                        .foregroundStyle(model.palette.muted)
                    TextField("写下可独立复用的判断、结论与成立条件", text: $bodyMarkdown, axis: .vertical)
                        .lineLimit(8...18)
                        .editorialField(palette: model.palette)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("关联案例")
                        .font(model.monoFont(10).weight(.bold))
                        .foregroundStyle(model.palette.muted)
                    if caseChoices.isEmpty && missingSelectedCaseIDs.isEmpty {
                        Text("当前没有可关联的案例。")
                            .font(model.bodyFont(12))
                            .foregroundStyle(model.palette.muted)
                    } else {
                        ForEach(caseChoices, id: \.id) { item in
                            Button {
                                toggleCase(item.id)
                            } label: {
                                Label(
                                    item.title,
                                    systemImage: selectedCaseIDs.contains(item.id) ? "checkmark.square.fill" : "square"
                                )
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(selectedCaseIDs.contains(item.id) ? model.palette.accent : model.palette.ink)
                        }
                    }
                    ForEach(missingSelectedCaseIDs, id: \.self) { id in
                        Button {
                            toggleCase(id)
                        } label: {
                            Label("已退出选本 · \(id)", systemImage: "checkmark.square.fill")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(model.palette.muted)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 420, idealWidth: 540, minHeight: 320, idealHeight: 450)
        .background { PaperGrid(palette: model.palette) }
        .safeAreaInset(edge: .top, spacing: 0) {
            InlineErrorBanner(message: $inlineError).environmentObject(model)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Button("取消", role: .cancel, action: dismiss.callAsFunction)
                    .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
                Spacer()
                Button("保存候选", action: save)
                    .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
                    .disabled(!canSave)
            }
            .padding(12)
            .background(model.palette.surface)
            .overlay(alignment: .top) { Divider().foregroundStyle(model.palette.line) }
        }
    }

    private var caseChoices: [ResearchCase] {
        var seen = Set<String>()
        return (model.cases + model.workspace.snapshots.map(\.record)).filter { seen.insert($0.id).inserted }
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !bodyMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var missingSelectedCaseIDs: [String] {
        let known = Set(caseChoices.map(\.id))
        return selectedCaseIDs.filter { !known.contains($0) }.sorted()
    }

    private func toggleCase(_ id: String) {
        if selectedCaseIDs.contains(id) {
            selectedCaseIDs.remove(id)
        } else {
            selectedCaseIDs.insert(id)
        }
    }

    private func save() {
        let order = caseChoices.map(\.id)
        let linkedCases = order.filter(selectedCaseIDs.contains) + missingSelectedCaseIDs
        let candidate = ObsidianCandidate(
            id: candidateID,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            bodyMarkdown: bodyMarkdown.trimmingCharacters(in: .whitespacesAndNewlines),
            caseIds: linkedCases,
            updatedAt: WorkbenchTime.now()
        )
        if model.saveObsidianCandidate(candidate) { dismiss() }
        else {
            inlineError = model.errorMessage ?? "沉淀候选未能保存。"
            model.errorMessage = nil
        }
    }
}
