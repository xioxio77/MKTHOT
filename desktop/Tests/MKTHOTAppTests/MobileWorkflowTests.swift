import Foundation
@testable import MKTHOTCore
import XCTest

@testable import MKTHOTApp

@MainActor
final class MobileWorkflowTests: XCTestCase {
    func testDigestCanBeRestoredAndSearchRoutingFocusesInboxItem() throws {
        let model = WorkbenchModel(paths: try isolatedPaths())
        let item = CollectedItem(
            itemId: "mobile", caseId: "case", figureNumber: 2, kind: .both,
            note: "长记录", updatedAt: "2026-01-01T00:00:00Z", withdrawn: false)
        try insert(item, into: model)

        model.digest(itemID: item.itemId)
        XCTAssertEqual(model.digestedItems.map(\.itemId), [item.itemId])
        model.restoreCollectedItem(item)
        XCTAssertEqual(model.pendingItems.map(\.itemId), [item.itemId])

        model.showCollectedItem(item, confirmMapping: { _ in true })
        XCTAssertEqual(model.station, .reader)
        XCTAssertEqual(model.selectedAsset, "second.png")
        XCTAssertEqual(model.readerTab, .notes)
        XCTAssertEqual(model.focusedCollectedItemID, item.itemId)
    }

    func testMobileItemsConvertToNoteAndBrainstormWithSourceLink() throws {
        let model = WorkbenchModel(paths: try isolatedPaths())
        let noteItem = CollectedItem(
            itemId: "note-item", caseId: "case", figureNumber: 2, kind: .note,
            note: "第二幅值得记住", updatedAt: "2026-01-01T00:00:00Z", withdrawn: false)
        let ideaItem = CollectedItem(
            itemId: "idea-item", caseId: "case", figureNumber: 1, kind: .deepDive,
            note: "继续核对第一幅", updatedAt: "2026-01-01T00:00:01Z", withdrawn: false)
        try insert(noteItem, ideaItem, into: model)

        XCTAssertTrue(model.convertCollectedItemToNote(noteItem, confirmMapping: { _ in true }))
        XCTAssertEqual(model.workspace.figureNotes.last?.asset, "second.png")
        XCTAssertEqual(model.workspace.figureNotes.last?.text, noteItem.note)
        XCTAssertTrue(model.isDigested(noteItem))

        XCTAssertTrue(model.convertCollectedItemToBrainstorm(ideaItem, confirmMapping: { _ in true }))
        XCTAssertEqual(model.workspace.brainstorms.last?.collectedItemIds, [ideaItem.itemId])
        XCTAssertEqual(model.workspace.brainstorms.last?.assets, ["first.png"])
        XCTAssertTrue(model.isDigested(ideaItem))
    }

    private func insert(_ items: CollectedItem..., into model: WorkbenchModel) throws {
        try model.store.transaction { workspace in
            workspace.collectedItems.append(contentsOf: items)
        }
        model.load()
    }

    private func isolatedPaths() throws -> WorkbenchPaths {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkthot-mobile-workflow-\(UUID().uuidString)", isDirectory: true)
        let repository = root.appendingPathComponent("repository", isDirectory: true)
        let directory = repository.appendingPathComponent("app/content/research-cases", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let index = ResearchCaseIndex(
            edition: "test", cases: [.init(id: "case", file: "case.json")], leads: [])
        let references = ["first.png", "second.png"].map {
            VisualReference(
                label: $0, observation: "Observation", url: "", sourcePageUrl: "", asset: $0,
                sha256: "", displayRights: "", observedAt: "")
        }
        let researchCase = ResearchCase(
            id: "case", title: "案例", dek: "Dek", question: "Question",
            sections: [], sources: [], channels: [], openQuestions: [],
            visualReferences: references, revision: "r1")
        try JSONEncoder().encode(index).write(to: directory.appendingPathComponent("index.json"))
        try JSONEncoder().encode(researchCase).write(to: directory.appendingPathComponent("case.json"))
        return WorkbenchPaths(environment: [
            "MKTHOT_REPOSITORY_ROOT": repository.path,
            "MKTHOT_PRIVATE_DIR": root.appendingPathComponent("private").path,
        ])
    }
}
