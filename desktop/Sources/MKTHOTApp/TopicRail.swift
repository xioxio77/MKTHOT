import MKTHOTCore
import SwiftUI

struct TopicRail: View {
    @EnvironmentObject private var model: WorkbenchModel

    let topics: [Topic]
    let selectedTopicID: String?
    let onSelect: (String) -> Void
    let onCreate: () -> Void
    let onEdit: (Topic) -> Void
    let onDelete: (Topic) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("专题").font(model.titleFont(22).bold())
                Spacer()
                Button("新建专题", systemImage: "plus", action: onCreate)
                    .labelStyle(.iconOnly)
                    .accessibilityLabel("新建专题")
                    .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
            }
            .padding(16)
            .background(model.palette.surface)
            .overlay(alignment: .bottom) { Divider().foregroundStyle(model.palette.line) }

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(topics) { topic in
                        HStack(alignment: .top, spacing: 8) {
                            Button {
                                onSelect(topic.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(topic.title).font(model.titleFont(16).bold())
                                    Text(topic.question)
                                        .font(model.bodyFont(11))
                                        .foregroundStyle(model.palette.muted)
                                        .lineLimit(3)
                                    Text("\(topic.caseIds.count) 案 · \(topic.pairs.count) 对")
                                        .font(model.monoFont(9))
                                        .foregroundStyle(model.palette.muted)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Menu {
                                Button("编辑专题", systemImage: "pencil") { onEdit(topic) }
                                Divider()
                                Button("删除专题", systemImage: "trash", role: .destructive) { onDelete(topic) }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                            .menuStyle(.borderlessButton)
                            .accessibilityLabel("管理专题 \(topic.title)")
                        }
                        .padding(14)
                        .background(topic.id == selectedTopicID ? model.palette.stamp : Color.clear)
                        .overlay(alignment: .bottom) { Divider().foregroundStyle(model.palette.line) }
                    }
                }
            }
            .scrollIndicators(.visible)
        }
        .background(model.palette.surface)
    }
}
