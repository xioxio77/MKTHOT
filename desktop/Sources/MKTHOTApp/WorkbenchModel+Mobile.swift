import AppKit
import Foundation
import MKTHOTCore

extension WorkbenchModel {
    private func verifyMapping(
        _ item: CollectedItem,
        in researchCase: ResearchCase,
        confirmMapping: (String) -> Bool
    ) -> Bool {
        guard item.figureNumber != nil || item.asset != nil else { return true }
        let refs = researchCase.visualReferences
        let position: Int
        if let number = item.figureNumber {
            guard number >= 1, number <= refs.count else {
                errorMessage = "这条手机收件标记了图 \(number)，但《\(researchCase.title)》当前只有 \(refs.count) 张原作。请核对案例版本后再打开。"
                return false
            }
            position = number - 1
        } else if let index = refs.firstIndex(where: { $0.asset == item.asset }) {
            position = index
        } else {
            errorMessage = "当前版本找不到手机记录指向的原图，请核对案例版本。"
            return false
        }
        let visual = refs[position]
        if let asset = item.asset, asset != visual.asset {
            errorMessage = "手机记录的文件名与现行图号不一致，请核对案例版本。"
            return false
        }
        let warning = "这个手机包未携带案例版本与稳定图片标识。《\(researchCase.title)》现行第 \(position + 1) 图是「\(visual.label)」。\n\(visual.observation)\n请先核对画面，再确认继续。"
        guard confirmMapping(warning) else {
            errorMessage = "尚未绑定这条手机记录。" + warning
            return false
        }
        importMessage = warning + " 已由你确认本次映射。"
        return true
    }

    private func readKey(for item: CollectedItem) -> String {
        // The mobile producer can revise an already digested item. A new version belongs in the inbox.
        "mobile/\(item.itemId.utf8.count):\(item.itemId)/\(item.updatedAt)"
    }

    var pendingItems: [CollectedItem] {
        let read = Set(workspace.readIds)
        return workspace.collectedItems.filter { !$0.withdrawn && !read.contains(readKey(for: $0)) }
    }

    var digestedItems: [CollectedItem] {
        let read = Set(workspace.readIds)
        return workspace.collectedItems.filter { !$0.withdrawn && read.contains(readKey(for: $0)) }
    }

    func isDigested(_ item: CollectedItem) -> Bool {
        workspace.readIds.contains(readKey(for: item))
    }

    func digest(itemID: String) {
        guard let item = pendingItems.first(where: { $0.itemId == itemID }) else { return }
        mutate { try store.setRead(true, recordID: readKey(for: item)) }
    }

    func restoreCollectedItem(_ item: CollectedItem) {
        mutate { try store.setRead(false, recordID: readKey(for: item)) }
    }

    @discardableResult
    func openCollectedItem(
        _ item: CollectedItem,
        confirmMapping: (String) -> Bool = { warning in
            WorkbenchModel.mappingConfirmation(warning)
        }
    ) -> Bool {
        guard let researchCase = cases.first(where: { $0.id == item.caseId }) else {
            errorMessage = "这条手机收件对应的案例（\(item.caseId)）已不在当前选本中，暂时无法打开。"
            return false
        }
        guard verifyMapping(item, in: researchCase, confirmMapping: confirmMapping) else { return false }
        if let number = item.figureNumber {
            selectCase(researchCase.id, asset: researchCase.visualReferences[number - 1].asset)
        } else {
            selectCase(researchCase.id, asset: item.asset)
        }
        return true
    }

    func showCollectedItem(
        _ item: CollectedItem,
        confirmMapping: (String) -> Bool = { warning in
            WorkbenchModel.mappingConfirmation(warning)
        }
    ) {
        guard openCollectedItem(item, confirmMapping: confirmMapping) else { return }
        focusedCollectedItemID = item.itemId
        readerTab = .notes
    }

    @discardableResult
    func convertCollectedItemToNote(
        _ item: CollectedItem,
        confirmMapping: (String) -> Bool = { warning in
            WorkbenchModel.mappingConfirmation(warning)
        }
    ) -> Bool {
        guard let researchCase = cases.first(where: { $0.id == item.caseId }),
            let asset = collectedAsset(for: item, in: researchCase)
        else {
            errorMessage = "这条手机收件没有可关联的原图，暂时不能转为图上批注。"
            return false
        }
        let noteText = item.note.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            ?? "来自手机收件的待深入线索"
        guard verifyMapping(item, in: researchCase, confirmMapping: confirmMapping) else { return false }
        let note = FigureNote(
            id: UUID().uuidString,
            caseId: researchCase.id,
            caseRevision: (try? researchCase.anchorRevision()) ?? researchCase.revision ?? "unknown",
            asset: asset,
            text: noteText,
            updatedAt: WorkbenchTime.now()
        )
        guard saveNote(note) else { return false }
        selectCase(researchCase.id, asset: asset)
        readerDrafts.prepare(note: note)
        focusedNoteID = note.id
        readerTab = .notes
        digest(itemID: item.itemId)
        return true
    }

    @discardableResult
    func convertCollectedItemToBrainstorm(
        _ item: CollectedItem,
        confirmMapping: (String) -> Bool = { warning in
            WorkbenchModel.mappingConfirmation(warning)
        }
    ) -> Bool {
        guard let researchCase = cases.first(where: { $0.id == item.caseId }) else {
            errorMessage = "这条手机收件对应的案例已不在当前选本中，暂时不能转为脑暴。"
            return false
        }
        let asset = collectedAsset(for: item, in: researchCase)
        guard verifyMapping(item, in: researchCase, confirmMapping: confirmMapping) else { return false }
        let idea = Brainstorm(
            id: UUID().uuidString,
            title: "来自手机 · \(researchCase.title)",
            bodyMarkdown: item.note ?? "待深入线索",
            caseIds: [researchCase.id],
            assets: asset.map { [$0] } ?? [],
            collectedItemIds: [item.itemId],
            updatedAt: WorkbenchTime.now()
        )
        guard saveBrainstorm(idea) else { return false }
        selectCase(researchCase.id, asset: asset)
        _ = readerDrafts.brainstorm(existing: idea, caseID: researchCase.id, anchorAsset: nil)
        focusedBrainstormID = idea.id
        readerTab = .brainstorm
        digest(itemID: item.itemId)
        return true
    }

    private static func mappingConfirmation(_ warning: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = "核对跨版本图序"
        alert.informativeText = warning
        alert.alertStyle = .warning
        alert.addButton(withTitle: "已核对，继续")
        alert.addButton(withTitle: "暂不处理")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func collectedAsset(for item: CollectedItem, in researchCase: ResearchCase) -> String? {
        if let number = item.figureNumber {
            guard number >= 1, number <= researchCase.visualReferences.count else { return nil }
            return researchCase.visualReferences[number - 1].asset
        }
        if let asset = item.asset {
            guard researchCase.visualReferences.contains(where: { $0.asset == asset }) else { return nil }
            return asset
        }
        if selectedCaseID == researchCase.id, let selectedAsset,
            researchCase.visualReferences.contains(where: { $0.asset == selectedAsset })
        {
            return selectedAsset
        }
        return researchCase.visualReferences.first?.asset
    }
}
