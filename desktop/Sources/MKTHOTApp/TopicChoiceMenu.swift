import SwiftUI

struct TopicChoiceMenu: View {
    @EnvironmentObject private var model: WorkbenchModel

    let title: String
    let choices: [TopicVisualChoice]
    @Binding var selection: String

    var body: some View {
        Menu {
            ForEach(choices) { choice in
                Button(choiceTitle(choice)) {
                    selection = choice.id
                }
            }
        } label: {
            HStack(spacing: 7) {
                Text(title)
                    .font(model.monoFont(9))
                    .foregroundStyle(model.palette.muted)
                Text(selectedTitle)
                    .font(model.bodyFont(11))
                    .foregroundStyle(model.palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9))
                    .foregroundStyle(model.palette.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 30)
            .background(model.palette.surface)
            .overlay { Rectangle().stroke(model.palette.line, lineWidth: 1) }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(title)
        .accessibilityValue(selectedTitle)
    }

    private var selectedTitle: String {
        choices.first(where: { $0.id == selection }).map(choiceTitle) ?? "尚未选择"
    }

    private func choiceTitle(_ choice: TopicVisualChoice) -> String {
        "\(choice.caseTitle) · \(choice.label)"
    }
}
