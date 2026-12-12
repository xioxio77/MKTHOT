import MKTHOTCore
import SwiftUI

struct TopicCompactBar: View {
    @EnvironmentObject private var model: WorkbenchModel

    let topics: [Topic]
    let selectedTopic: Topic?
    let onSelect: (String) -> Void
    let onCreate: () -> Void
    let onEdit: (Topic) -> Void
    let onDelete: (Topic) -> Void

    var body: some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(topics) { topic in
                    Button(topic.title) { onSelect(topic.id) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(selectedTopic?.title ?? "选择专题")
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 28)
                .background(model.palette.surface)
                .overlay { Rectangle().stroke(model.palette.line, lineWidth: 1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .font(model.titleFont(15).bold())
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help(selectedTopic.map { "\($0.title)\n\($0.question)" } ?? "选择专题")
            .accessibilityValue(selectedTopic?.question ?? "尚未选择专题")
            Button("新建专题", systemImage: "plus", action: onCreate).labelStyle(.iconOnly)
            if let selectedTopic {
                Button("编辑专题", systemImage: "pencil") { onEdit(selectedTopic) }
                    .labelStyle(.iconOnly)
                Button("删除专题", systemImage: "trash") { onDelete(selectedTopic) }
                    .labelStyle(.iconOnly)
            }
        }
        .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
        .padding(.horizontal, 8)
        .frame(minHeight: 38)
        .background(model.palette.surface)
        .overlay(alignment: .bottom) { Divider().foregroundStyle(model.palette.line) }
    }
}
