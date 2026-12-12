import SwiftUI

struct TopicComparisonPanel: View {
    @EnvironmentObject private var model: WorkbenchModel

    let marker: String
    let choice: TopicVisualChoice?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(marker)
                    .font(model.monoFont(10).bold())
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(model.palette.royal)
                Text(choice.map { "\($0.caseTitle) · \($0.label)" } ?? "尚未选择")
                    .font(model.bodyFont(12)).lineLimit(2)
            }
            if let choice {
                TopicComparisonArtwork(choice: choice)
                    .id(choice.id)
                    .frame(minHeight: 60, maxHeight: .infinity)
                    .help(choice.observation)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "photo")
                    Text("选择原作后开始比较")
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
