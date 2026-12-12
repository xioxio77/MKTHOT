import MKTHOTCore
import SwiftUI

struct CandidateRowView: View {
    @EnvironmentObject private var model: WorkbenchModel

    let candidate: ObsidianCandidate
    let isSelectedForExport: Bool
    let toggleExport: () -> Void
    let edit: () -> Void
    let requestDeletion: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(
                isSelectedForExport ? "取消选择导出" : "选择导出",
                systemImage: isSelectedForExport ? "checkmark.square.fill" : "square",
                action: toggleExport
            )
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(isSelectedForExport ? model.palette.accent : model.palette.muted)

            VStack(alignment: .leading, spacing: 5) {
                Text(candidate.title)
                    .font(model.titleFont(16).weight(.semibold))
                Text(candidate.bodyMarkdown)
                    .font(model.bodyFont(12))
                    .foregroundStyle(model.palette.muted)
                    .lineLimit(3)
                if !candidate.caseIds.isEmpty {
                    Text("关联 \(candidate.caseIds.count) 个案例")
                        .font(model.monoFont(9))
                        .foregroundStyle(model.palette.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Menu("候选操作", systemImage: "ellipsis.circle") {
                Button("编辑", systemImage: "pencil", action: edit)
                Button("删除", systemImage: "trash", role: .destructive, action: requestDeletion)
            }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton)
        }
        .padding(12)
        .background(model.palette.surface)
        .overlay { Rectangle().stroke(model.palette.line, lineWidth: 1) }
    }
}
