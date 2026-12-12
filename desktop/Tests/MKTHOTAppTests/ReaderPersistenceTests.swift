import AppKit
import MKTHOTCore
import XCTest
@testable import MKTHOTApp

@MainActor
final class ReaderPersistenceTests: XCTestCase {
    private func makeModel() throws -> WorkbenchModel {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let model = WorkbenchModel(paths: WorkbenchPaths(environment: ["MKTHOT_PRIVATE_DIR": directory.path]))
        model.selectCase(try XCTUnwrap(model.cases.first { !$0.visualReferences.isEmpty }).id)
        return model
    }

    func testTerminateRestoresMultipleDraftsAndDiscardClearsPinsAndDisk() throws {
        let model = try makeModel()
        let item = try XCTUnwrap(model.selectedCase)
        let asset = try XCTUnwrap(model.selectedAsset)
        let pin = Pin(x: 0.3, y: 0.7)
        let note = model.readerDrafts.createNote(caseID: item.id, asset: asset, pin: pin,
                                                 revision: try item.anchorRevision())
        model.readerDrafts.updateNote(caseID: item.id, asset: asset, noteID: note.id, text: "第一行\n第二行")
        XCTAssertEqual(model.readerMarkers(in: item, asset: asset).map(\.pin), [pin])
        let next = try XCTUnwrap(model.cases.first { $0.id != item.id })
        model.selectCase(next.id)
        let idea = model.readerDrafts.brainstorm(existing: nil, caseID: next.id, anchorAsset: model.selectedAsset)
        model.readerDrafts.updateBrainstorm(id: idea.id, title: "未定稿", body: "退出前最后一句")
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
        let persisted = try model.store.read()
        XCTAssertNotNil(persisted.lastSession?.draft)
        XCTAssertTrue(persisted.figureNotes.isEmpty && persisted.brainstorms.isEmpty)
        let restored = WorkbenchModel(paths: model.paths)
        XCTAssertEqual(restored.readerDrafts.brainstorm(id: idea.id)?.body, "退出前最后一句")
        XCTAssertEqual(restored.readerDrafts.brainstorm(id: idea.id)?.title, "未定稿")
        restored.focusedBrainstormID = idea.id
        restored.discardBrainstorm(id: idea.id)
        XCTAssertNil(restored.focusedBrainstormID)
        XCTAssertNil(restored.readerDrafts.brainstorm(id: idea.id))
        restored.selectCase(item.id, asset: asset)
        XCTAssertEqual(restored.readerDrafts.notes(caseID: item.id, asset: asset).first?.text, "第一行\n第二行")
        XCTAssertEqual(restored.readerMarkers(in: item, asset: asset).map(\.id), [note.id])
        var revised = item
        revised.revision = "new-version"
        XCTAssertTrue(restored.readerMarkers(in: revised, asset: asset).isEmpty)
        restored.focusedNoteID = note.id
        restored.discardNote(caseID: item.id, asset: asset, noteID: note.id)
        XCTAssertNil(restored.focusedNoteID)
        XCTAssertTrue(restored.readerMarkers(in: item, asset: asset).isEmpty)
        XCTAssertNil(try restored.store.read().lastSession?.draft)
        XCTAssertNil(WorkbenchModel(paths: model.paths).readerDrafts.brainstorm(id: idea.id))
    }

    func testCommittedDraftDoesNotReappearAndLegacyPlainTextIsPreserved() throws {
        let model = try makeModel()
        var session = try XCTUnwrap(model.workspace.lastSession)
        session.draft = "旧版正文草稿\n留下一句"
        try model.store.saveSession(session)
        let restored = WorkbenchModel(paths: model.paths)
        let draft = try XCTUnwrap(restored.readerDrafts.brainstorms(caseID: session.caseId).first)
        XCTAssertEqual(draft.body, session.draft)
        restored.flushPendingChanges()
        XCTAssertTrue(restored.saveBrainstorm(Brainstorm(id: draft.id, title: draft.title,
            bodyMarkdown: draft.body, caseIds: [session.caseId], updatedAt: WorkbenchTime.now())))
        XCTAssertNil(try restored.store.read().lastSession?.draft)
        restored.readerDrafts.updateBrainstorm(id: draft.id, body: "编辑已保存内容")
        restored.flushPendingChanges()
        let reopened = WorkbenchModel(paths: model.paths)
        XCTAssertEqual(reopened.readerDrafts.brainstorm(id: draft.id)?.body, "编辑已保存内容")
        XCTAssertEqual(reopened.workspace.brainstorms.first?.bodyMarkdown, session.draft)
    }

    func testReloadInvalidatesCachedArtworkAndRefreshesCatalog() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = root.appendingPathComponent("app/content/research-cases")
        let materials = library.appendingPathComponent("materials")
        try FileManager.default.createDirectory(at: materials, withIntermediateDirectories: true)
        let paths = WorkbenchPaths(environment: ["MKTHOT_REPOSITORY_ROOT": root.path,
                                                 "MKTHOT_PRIVATE_DIR": root.appendingPathComponent("private").path])
        var item = try XCTUnwrap(makeModel().selectedCase)
        let asset = try XCTUnwrap(item.visualReferences.first?.asset)
        let url = materials.appendingPathComponent(asset)
        try Data().write(to: url)
        let encoder = JSONEncoder()
        try encoder.encode(ResearchCaseIndex(edition: "test", cases: [.init(id: item.id, file: "case.json")],
                                             leads: [])).write(to: library.appendingPathComponent("index.json"))
        try encoder.encode(item).write(to: library.appendingPathComponent("case.json"))
        let model = WorkbenchModel(paths: paths)
        model.selectCase(item.id)
        model.inDarkroom = true
        let generation = model.artworkGeneration
        XCTAssertNotNil(model.imageURL(asset: asset))
        try FileManager.default.removeItem(at: url)
        item.visualReferences = []
        item.revision = "no-images"
        try encoder.encode(item).write(to: library.appendingPathComponent("case.json"))
        model.reloadCatalog()
        XCTAssertNil(model.loadError)
        XCTAssertEqual(model.selectedCase?.revision, "no-images")
        XCTAssertNil(model.imageURL(asset: asset))
        XCTAssertNotEqual(model.artworkGeneration, generation)
        XCTAssertFalse(model.inDarkroom)
        XCTAssertNil(model.selectedAsset)
        XCTAssertEqual(model.workspace.snapshots.count, 1)
    }
}
