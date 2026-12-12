import Foundation
import MKTHOTCore
import SwiftUI

struct MobileCaseInbox: View {
    @EnvironmentObject private var model: WorkbenchModel
    let researchCase: ResearchCase
    @State private var isExpanded = true

    private var items: [CollectedItem] {
        model.workspace.collectedItems.filter { $0.caseId == researchCase.id && !$0.withdrawn }
            .sorted { lhs, rhs in
                if lhs.itemId == rhs.itemId { return false }
                if lhs.itemId == model.focusedCollectedItemID { return true }
                if rhs.itemId == model.focusedCollectedItemID { return false }
                return lhs.updatedAt > rhs.updatedAt
            }
    }

    var body: some View {
        if !items.isEmpty {
            DisclosureGroup("手机收件 · \(items.count)", isExpanded: $isExpanded) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(items, id: \.itemId) { item in
                        itemCard(item)
                            .id(item.itemId)
                    }
                }
                .padding(.top, 8)
            }
            .font(model.bodyFont(12))
            .onChange(of: model.focusedCollectedItemID) { itemID in
                if items.contains(where: { $0.itemId == itemID }) { isExpanded = true }
            }
        }
    }

    private func itemCard(_ item: CollectedItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Text(item.kind.inboxLabel)
                    .font(model.monoFont(9))
                    .foregroundStyle(model.palette.accent)
                if let number = item.figureNumber {
                    Button(String(format: "图 %02d", number)) {
                        model.showCollectedItem(item)
                    }
                    .buttonStyle(.plain)
                    .font(model.monoFont(9))
                    .foregroundStyle(model.palette.accent)
                }
                Spacer()
                Text(model.isDigested(item) ? "已消化" : "待处理")
                    .font(model.monoFont(9))
                    .foregroundStyle(model.palette.muted)
            }
            Text(item.note.flatMap { $0.isEmpty ? nil : $0 } ?? "待深入线索")
                .font(model.bodyFont(12))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            ViewThatFits(in: .horizontal) {
                actionButtons(for: item)
                ScrollView(.horizontal) {
                    actionButtons(for: item)
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            item.itemId == model.focusedCollectedItemID
                ? model.palette.stamp : model.palette.stamp.opacity(0.55))
        .overlay {
            Rectangle().stroke(
                item.itemId == model.focusedCollectedItemID ? model.palette.accent : model.palette.line,
                lineWidth: 1)
        }
    }

    private func actionButtons(for item: CollectedItem) -> some View {
        HStack(spacing: 12) {
            if !model.isDigested(item) {
                Button("标记已消化") { model.digest(itemID: item.itemId) }
            } else {
                Button("恢复到待处理") { model.restoreCollectedItem(item) }
            }
            Button("转为图上批注") { model.convertCollectedItemToNote(item) }
                .disabled(researchCase.visualReferences.isEmpty)
            Button("转为脑暴") { model.convertCollectedItemToBrainstorm(item) }
        }
        .buttonStyle(.plain)
        .font(model.bodyFont(11))
        .foregroundStyle(model.palette.accent)
    }
}

extension MobileKind {
    var inboxLabel: String {
        switch self {
        case .note: "记一句"
        case .deepDive: "想深入"
        case .both: "两者"
        }
    }
}
