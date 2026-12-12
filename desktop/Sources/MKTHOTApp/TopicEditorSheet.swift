import MKTHOTCore
import SwiftUI

struct TopicEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: WorkbenchModel
    @State private var draft: TopicDraft
    @State private var inlineError: String?

    private let originalID: String?
    private let onSave: (Topic) -> Bool

    init(topic: Topic?, onSave: @escaping (Topic) -> Bool) {
        originalID = topic?.id
        _draft = State(initialValue: TopicDraft(topic: topic))
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("专题信息") {
                    TextField("专题标题", text: $draft.title)
                        .editorialField(palette: model.palette)
                    TextField("研究问题", text: $draft.question, axis: .vertical)
                        .lineLimit(2...5)
                        .editorialField(palette: model.palette)
                    TextField("专题脑暴备注", text: $draft.brainstormMarkdown, axis: .vertical)
                        .lineLimit(4...10)
                        .editorialField(palette: model.palette)
                }
                Section("关联案例（至少两案）") {
                    ForEach(model.cases, id: \.id) { item in
                        Toggle(item.title, isOn: caseBinding(item.id))
                            .disabled(draft.pairs.contains { $0.a == item.id || $0.b == item.id })
                    }
                    Text("已用于案例对照的关联案例需先删除相应对照，才能移出专题。")
                        .font(model.bodyFont(11))
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(originalID == nil ? "新建专题" : "编辑专题")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: dismiss.callAsFunction)
                        .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
                        .disabled(!draft.canSave)
                }
            }
        }
        .frame(minWidth: 450, idealWidth: 540, minHeight: 350, idealHeight: 450)
        .safeAreaInset(edge: .top, spacing: 0) {
            InlineErrorBanner(message: $inlineError).environmentObject(model)
        }
    }

    private func caseBinding(_ caseID: String) -> Binding<Bool> {
        Binding(
            get: { draft.caseIDs.contains(caseID) },
            set: { selected in
                if selected {
                    if !draft.caseIDs.contains(caseID) { draft.caseIDs.append(caseID) }
                } else {
                    draft.caseIDs.removeAll { $0 == caseID }
                }
            }
        )
    }

    private func save() {
        guard let topic = draft.topic(id: originalID ?? UUID().uuidString) else { return }
        if onSave(topic) { dismiss() }
        else {
            inlineError = model.errorMessage ?? "专题未能保存，请检查后重试。"
            model.errorMessage = nil
        }
    }
}

private struct TopicDraft {
    let wasSingleCaseComparison: Bool
    var title: String
    var question: String
    var caseIDs: [String]
    var pairs: [TopicPair]
    var brainstormMarkdown: String

    init(topic: Topic?) {
        wasSingleCaseComparison = topic?.caseIds.count == 1 && topic?.pairs.contains { $0.a == $0.b } == true
        title = topic?.title ?? ""
        question = topic?.question ?? ""
        caseIDs = topic?.caseIds ?? []
        pairs = topic?.pairs ?? []
        brainstormMarkdown = topic?.brainstormMarkdown ?? ""
    }

    var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (caseIDs.count >= 2 || (wasSingleCaseComparison && caseIDs.count == 1))
    }

    func topic(id: String) -> Topic? {
        guard canSave else { return nil }
        return Topic(
            id: id,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            question: question.trimmingCharacters(in: .whitespacesAndNewlines),
            caseIds: caseIDs,
            pairs: pairs,
            brainstormMarkdown: brainstormMarkdown,
            updatedAt: WorkbenchTime.now()
        )
    }
}
