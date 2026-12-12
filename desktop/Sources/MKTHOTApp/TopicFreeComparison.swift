import SwiftUI

struct TopicFreeComparison: View {
    @EnvironmentObject private var model: WorkbenchModel

    let onCreateTopic: () -> Void

    @State private var leftID = ""
    @State private var rightID = ""

    private var choices: [TopicVisualChoice] {
        TopicVisualChoice.choices(caseIDs: model.cases.map(\.id), cases: model.cases)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("临时双图对照")
                        .font(model.titleFont(22).bold())
                    Text("可先自由看图。创建专题后才能保存对照判断。")
                        .font(model.bodyFont(12))
                        .foregroundStyle(model.palette.muted)
                }
                Spacer()
                Button("新建专题", systemImage: "plus", action: onCreateTopic)
                    .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
            }
            .padding(14)
            .background(model.palette.surface)
            .overlay(alignment: .bottom) { Divider().foregroundStyle(model.palette.line) }

            HStack(spacing: 12) {
                TopicChoiceMenu(title: "A 侧原作", choices: choices, selection: $leftID)
                TopicChoiceMenu(title: "B 侧原作", choices: choices, selection: $rightID)
            }
            .padding(12)
            .background(model.palette.surface)
            .overlay(alignment: .bottom) { Divider().foregroundStyle(model.palette.line) }

            GeometryReader { geometry in
                HStack(alignment: .top, spacing: 1) {
                    TopicComparisonPanel(marker: "A", choice: selectedChoice(leftID))
                        .frame(width: max(0, (geometry.size.width - 1) / 2))
                    TopicComparisonPanel(marker: "B", choice: selectedChoice(rightID))
                        .frame(width: max(0, (geometry.size.width - 1) / 2))
                }
            }
        }
        .onAppear(perform: normalizeSelection)
        .onChange(of: choices) { _ in normalizeSelection() }
    }

    private func selectedChoice(_ id: String) -> TopicVisualChoice? {
        choices.first { $0.id == id }
    }

    private func normalizeSelection() {
        if !choices.contains(where: { $0.id == leftID }) {
            leftID = choices.first?.id ?? ""
        }
        if !choices.contains(where: { $0.id == rightID }) {
            let leftCaseID = selectedChoice(leftID)?.caseID
            rightID = choices.first { $0.caseID != leftCaseID }?.id
                ?? choices.first { $0.id != leftID }?.id
                ?? leftID
        }
    }
}
