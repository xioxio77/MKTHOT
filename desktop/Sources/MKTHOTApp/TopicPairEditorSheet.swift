import MKTHOTCore
import SwiftUI

struct TopicPairEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: WorkbenchModel

    let topic: Topic
    let pair: TopicPair?
    let onSave: (TopicPair) -> Bool

    @State private var leftID: String
    @State private var rightID: String
    @State private var inlineError: String?

    init(topic: Topic, pair: TopicPair?, onSave: @escaping (TopicPair) -> Bool) {
        self.topic = topic
        self.pair = pair
        self.onSave = onSave
        _leftID = State(initialValue: Self.choiceID(caseID: pair?.a, asset: pair?.aAsset) ?? "")
        _rightID = State(initialValue: Self.choiceID(caseID: pair?.b, asset: pair?.bAsset) ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                TopicChoiceMenu(title: "A 侧原作", choices: choices, selection: $leftID)
                TopicChoiceMenu(title: "B 侧原作", choices: choices, selection: $rightID)
                Text("两侧可以来自不同案例，也可以选择同一案例的两张不同原图。")
                    .font(model.bodyFont(12))
                    .foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .navigationTitle(pair == nil ? "添加案例对照" : "编辑案例对照")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: dismiss.callAsFunction)
                        .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
                        .disabled(!canSave)
                }
            }
        }
        .frame(minWidth: 480, minHeight: 280)
        .onAppear(perform: normalizeSelection)
        .safeAreaInset(edge: .top, spacing: 0) {
            InlineErrorBanner(message: $inlineError).environmentObject(model)
        }
    }

    private var choices: [TopicVisualChoice] {
        var available = TopicVisualChoice.choices(caseIDs: topic.caseIds, cases: model.cases)
        for endpoint in [(pair?.a, pair?.aAsset), (pair?.b, pair?.bAsset)] {
            guard let caseID = endpoint.0, let asset = endpoint.1,
                  !available.contains(where: { $0.caseID == caseID && $0.asset == asset }) else { continue }
            let title = model.cases.first { $0.id == caseID }?.title ?? caseID
            available.append(TopicVisualChoice(
                caseID: caseID, caseTitle: title, asset: asset,
                label: "素材缺失 · \(asset)", observation: "原专题引用的素材当前不可用。"))
        }
        return available
    }

    private var canSave: Bool {
        guard let left = choices.first(where: { $0.id == leftID }),
              let right = choices.first(where: { $0.id == rightID }) else { return false }
        return left.caseID != right.caseID || left.asset != right.asset
    }

    private func normalizeSelection() {
        if leftID.isEmpty || !choices.contains(where: { $0.id == leftID }) {
            leftID = preferredChoiceID(caseID: pair?.a, asset: pair?.aAsset) ?? choices.first?.id ?? ""
        }
        if rightID.isEmpty || !choices.contains(where: { $0.id == rightID }) {
            rightID = preferredChoiceID(caseID: pair?.b, asset: pair?.bAsset)
                ?? choices.first(where: {
                    $0.caseID != choices.first(where: { $0.id == leftID })?.caseID
                })?.id
                ?? choices.first(where: { $0.id != leftID })?.id
                ?? ""
        }
    }

    private func save() {
        guard canSave,
              let left = choices.first(where: { $0.id == leftID }),
              let right = choices.first(where: { $0.id == rightID }) else { return }
        let saved = onSave(TopicPair(
            a: left.caseID,
            b: right.caseID,
            aAsset: left.asset,
            bAsset: right.asset,
            judgment: pair?.judgment ?? ""
        ))
        if saved { dismiss() }
        else { captureModelError("这组对照未能保存，请检查后重试。") }
    }

    private func preferredChoiceID(caseID: String?, asset: String?) -> String? {
        guard let caseID else { return nil }
        if let asset { return Self.choiceID(caseID: caseID, asset: asset) }
        return choices.first { $0.caseID == caseID }?.id
    }

    private static func choiceID(caseID: String?, asset: String?) -> String? {
        guard let caseID else { return nil }
        return caseID + "\u{0}" + (asset ?? "")
    }

    private func captureModelError(_ fallback: String) {
        inlineError = model.errorMessage ?? fallback
        model.errorMessage = nil
    }

}
