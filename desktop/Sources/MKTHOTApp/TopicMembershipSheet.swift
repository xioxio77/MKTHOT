import MKTHOTCore
import SwiftUI

struct TopicMembershipSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: WorkbenchModel

    let caseID: String
    var note: String?

    @State private var isCreating = false
    @State private var title = ""
    @State private var question = ""
    @State private var selectedCaseIDs: Set<String> = []
    @State private var inlineError: String?

    var body: some View {
        NavigationStack {
            Group {
                if isCreating {
                    createForm
                } else {
                    topicList
                }
            }
            .navigationTitle("发起或加入专题")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: dismiss.callAsFunction)
                        .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
                }
                ToolbarItem(placement: .primaryAction) {
                    if isCreating {
                        Button("创建", action: createTopic)
                            .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
                            .disabled(!canCreate)
                    } else {
                        Button("新建专题", systemImage: "plus", action: startCreating)
                            .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
                    }
                }
            }
        }
        .frame(minWidth: 480, minHeight: 420)
        .safeAreaInset(edge: .top, spacing: 0) {
            InlineErrorBanner(message: $inlineError).environmentObject(model)
        }
    }

    private var topicList: some View {
        List {
            if model.workspace.topics.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "rectangle.stack.badge.plus")
                    Text("还没有专题").font(model.titleFont(18).bold())
                    Text("新建专题时再选择至少一个案例进行对照。")
                        .font(model.bodyFont(12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 220)
            } else {
                ForEach(model.workspace.topics) { topic in
                    Button {
                        join(topic)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(topic.title).font(model.titleFont(16).bold())
                            Text(topic.question)
                                .font(model.bodyFont(12))
                                .foregroundStyle(.secondary)
                            Text(topic.caseIds.contains(caseID) ? "已关联，可追加本条备注" : "加入此专题")
                                .font(model.monoFont(10))
                                .foregroundStyle(model.palette.accent)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("将当前案例加入这个专题")
                }
            }
        }
    }

    private var createForm: some View {
        Form {
            TextField("专题标题", text: $title)
                .editorialField(palette: model.palette)
            TextField("研究问题", text: $question, axis: .vertical)
                .lineLimit(2...5)
                .editorialField(palette: model.palette)
            Section("再选至少一个案例") {
                ForEach(model.cases.filter { $0.id != caseID }, id: \.id) { item in
                    Toggle(item.title, isOn: selectionBinding(item.id))
                }
            }
        }
        .formStyle(.grouped)
    }

    private var canCreate: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !selectedCaseIDs.isEmpty
    }

    private func selectionBinding(_ candidateID: String) -> Binding<Bool> {
        Binding(
            get: { selectedCaseIDs.contains(candidateID) },
            set: { selected in
                if selected { selectedCaseIDs.insert(candidateID) }
                else { selectedCaseIDs.remove(candidateID) }
            }
        )
    }

    private func startCreating() {
        selectedCaseIDs = []
        isCreating = true
    }

    private func join(_ topic: Topic) {
        if model.addCase(caseID, toTopic: topic.id, note: note) { dismiss() }
        else { captureModelError("当前案例未能加入专题，请重试。") }
    }

    private func createTopic() {
        guard canCreate else { return }
        var caseIDs = [caseID]
        caseIDs.append(contentsOf: model.cases.map(\.id).filter(selectedCaseIDs.contains))
        let topic = Topic(
            id: UUID().uuidString,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            question: question.trimmingCharacters(in: .whitespacesAndNewlines),
            caseIds: caseIDs,
            brainstormMarkdown: note ?? "",
            updatedAt: WorkbenchTime.now()
        )
        if model.saveTopic(topic) { dismiss() }
        else { captureModelError("专题未能创建，请重试。") }
    }

    private func captureModelError(_ fallback: String) {
        inlineError = model.errorMessage ?? fallback
        model.errorMessage = nil
    }
}
