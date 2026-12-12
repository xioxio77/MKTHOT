import Foundation
import XCTest

@testable import MKTHOTCore

final class StorageTests: XCTestCase {
    private var roots: [URL] = []

    override func tearDownWithError() throws {
        for root in roots { try? FileManager.default.removeItem(at: root) }
    }

    func testAtomicReplacementAndPrivatePermissions() throws {
        let root = temporaryRoot()
        let url = root.appendingPathComponent("private/value.json")
        try AtomicJSONStore.write(Data("first".utf8), to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        try AtomicJSONStore.write(Data("second".utf8), to: url)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "second")
        try AtomicJSONStore.validatePrivatePermissions(at: url)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path),
            ["value.json"]
        )
    }

    func testReadRejectsWidePermissionsAndWorkspaceSymlink() throws {
        let wideRoot = temporaryRoot()
        let wideStore = PrivateWorkspaceStore(repositoryRoot: wideRoot)
        try wideStore.transaction { $0.readIds = ["safe"] }
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o644],
            ofItemAtPath: wideStore.workspaceURL.path
        )
        XCTAssertThrowsError(try wideStore.read()) { error in
            XCTAssertEqual(error as? AtomicJSONStoreError, .invalidPermissions(0o644))
        }

        let linkedRoot = temporaryRoot()
        let linkedStore = PrivateWorkspaceStore(repositoryRoot: linkedRoot)
        try FileManager.default.createDirectory(
            at: linkedStore.privateDirectory,
            withIntermediateDirectories: true
        )
        let target = linkedRoot.appendingPathComponent("outside.json")
        try AtomicJSONStore.write(PrivateWorkspace(), to: target)
        try FileManager.default.createSymbolicLink(
            at: linkedStore.workspaceURL,
            withDestinationURL: target
        )
        XCTAssertThrowsError(try linkedStore.read()) { error in
            XCTAssertEqual(error as? AtomicJSONStoreError, .invalidFileType)
        }
    }

    func testAtomicStoreRejectsNonFileURL() throws {
        let url = try XCTUnwrap(URL(string: "https://example.invalid/private.json"))
        XCTAssertThrowsError(try AtomicJSONStore.write(Data(), to: url)) { error in
            XCTAssertEqual(error as? AtomicJSONStoreError, .invalidFileURL)
        }
    }

    func testDifferentStoreInstancesDoNotLoseConcurrentTransactions() throws {
        let root = temporaryRoot()
        let stores = (0..<8).map { _ in PrivateWorkspaceStore(repositoryRoot: root) }
        DispatchQueue.concurrentPerform(iterations: 80) { index in
            do {
                try stores[index % stores.count].transaction { workspace in
                    workspace.readIds.append("read-\(index)")
                }
            } catch {
                XCTFail("Concurrent transaction failed: \(error)")
            }
        }
        let restored = try stores[0].read()
        XCTAssertEqual(Set(restored.readIds), Set((0..<80).map { "read-\($0)" }))
        try AtomicJSONStore.validatePrivatePermissions(at: stores[0].workspaceURL)
    }

    func testPublicOriginalAndReadAPIsAndNoOpWrite() throws {
        let store = PrivateWorkspaceStore(repositoryRoot: temporaryRoot())
        try store.editOriginals { originals in
            originals.captures.append(
                OriginalCapture(
                    id: "capture", kind: .screenshot, path: "capture.png"
                ))
        }
        try store.setRead(true, recordID: "record")
        let before = try FileManager.default.attributesOfItem(atPath: store.workspaceURL.path)
        try store.setRead(true, recordID: "record")
        let after = try FileManager.default.attributesOfItem(atPath: store.workspaceURL.path)
        XCTAssertEqual(before[.systemFileNumber] as? NSNumber, after[.systemFileNumber] as? NSNumber)
        XCTAssertEqual(try store.read().originals.captures.map(\.id), ["capture"])
        XCTAssertEqual(try store.read().readIds, ["record"])
        try store.setRead(false, recordID: "record")
        XCTAssertTrue(try store.read().readIds.isEmpty)
    }

    func testPrivateWritePathRejectsSymlinkedComponents() throws {
        for component in ["app", "var", "workbench-private", "exports"] {
            let root = temporaryRoot()
            let target = root.appendingPathComponent("target-\(component)", isDirectory: true)
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            let app = root.appendingPathComponent("app", isDirectory: true)
            let variable = app.appendingPathComponent("var", isDirectory: true)
            let privateDirectory = variable.appendingPathComponent("workbench-private", isDirectory: true)
            let link: URL
            switch component {
            case "app":
                link = app
            case "var":
                try FileManager.default.createDirectory(at: app, withIntermediateDirectories: false)
                link = variable
            case "workbench-private":
                try FileManager.default.createDirectory(at: variable, withIntermediateDirectories: true)
                link = privateDirectory
            default:
                try FileManager.default.createDirectory(
                    at: privateDirectory, withIntermediateDirectories: true)
                link = privateDirectory.appendingPathComponent("exports", isDirectory: true)
            }
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
            let store = PrivateWorkspaceStore(repositoryRoot: root)
            let action =
                component == "exports"
                ? { try store.preparedExportDirectory() }
                : {
                    try store.saveSession(nil)
                    return store.privateDirectory
                }
            XCTAssertThrowsError(try action()) { error in
                XCTAssertEqual(error as? PrivateWorkspaceStoreError, .unsafeDirectory(link.path))
            }
        }
    }

    func testRefreshCatalogCapturesRevisionThroughCanonicalRepository() throws {
        let root = temporaryRoot()
        let directory = root.appendingPathComponent("app/content/research-cases", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let caseURL = directory.appendingPathComponent("case-1.json")
        let index = ResearchCaseIndex(
            edition: "v2",
            cases: [ResearchCaseIndexEntry(id: "case-1", file: "case-1.json")],
            leads: []
        )
        try JSONEncoder().encode(index).write(to: directory.appendingPathComponent("index.json"))
        let first = researchCase(revision: "r1", title: "First")
        try JSONEncoder().encode(first).write(to: caseURL)
        let store = PrivateWorkspaceStore(repositoryRoot: root)
        try store.refreshCatalog(capturedAt: "2026-12-03T01:00:00Z")
        var second = first
        second.revision = "r2"
        second.title = "Second"
        try JSONEncoder().encode(second).write(to: caseURL)
        try store.refreshCatalog(capturedAt: "2026-12-03T02:00:00Z")
        let workspace = try store.read()
        XCTAssertEqual(workspace.catalog, [second])
        XCTAssertEqual(workspace.snapshots.map(\.record), [first])
        XCTAssertEqual(workspace.snapshots.map(\.reason), [.revised])
    }

    func testSessionAndEditingHistoryRoundTrip() throws {
        let store = PrivateWorkspaceStore(repositoryRoot: temporaryRoot())
        let session = LastSession(
            caseId: "case-1", caseRevision: "r2", asset: "asset-1",
            figureNumber: 3, sectionIndex: 2, paragraphIndex: 1,
            scrollAnchor: "paragraph-1", draft: "draft"
        )
        try store.saveSession(session)

        let first = FigureNote(
            id: "note", caseId: "case-1", caseRevision: "r1", asset: "asset-1",
            pin: Pin(x: 0.25, y: 0.75), text: "first", updatedAt: "2026-12-03T01:00:00Z"
        )
        try store.upsertFigureNote(first)
        var revised = first
        revised.text = "second"
        revised.pin = Pin(x: 0.5, y: 0.5)
        revised.updatedAt = "2026-12-03T02:00:00Z"
        revised.editHistory = [NoteEdit(text: "forged", withdrawn: false, updatedAt: "x")]
        try store.upsertFigureNote(revised)
        try store.withdrawFigureNote(id: first.id, updatedAt: "2026-12-03T03:00:00Z")
        try store.restoreFigureNote(id: first.id, updatedAt: "2026-12-03T04:00:00Z")

        let highlight = TextHighlight(
            id: "highlight", caseId: "case-1", caseRevision: "r1", sectionIndex: 0,
            quote: "quote", occurrence: 1, comment: "comment-1", linkedAsset: "asset-1",
            updatedAt: "2026-12-03T01:00:00Z"
        )
        try store.upsertTextHighlight(highlight)
        var changedHighlight = highlight
        changedHighlight.comment = "comment-2"
        changedHighlight.updatedAt = "2026-12-03T02:00:00Z"
        try store.upsertTextHighlight(changedHighlight)
        try store.withdrawTextHighlight(id: highlight.id, updatedAt: "2026-12-03T03:00:00Z")

        let restored = try store.read()
        XCTAssertEqual(restored.lastSession, session)
        XCTAssertEqual(restored.figureNotes[0].editHistory.map(\.text), ["first", "second", "second"])
        XCTAssertEqual(restored.figureNotes[0].editHistory.first?.pin, first.pin)
        XCTAssertEqual(restored.figureNotes[0].pin, revised.pin)
        XCTAssertFalse(restored.figureNotes[0].withdrawn)
        XCTAssertEqual(restored.textHighlights[0].editHistory.map(\.text), ["comment-1", "comment-2"])
        XCTAssertTrue(restored.textHighlights[0].withdrawn)
    }

    func testAnchorChangesAreRejected() throws {
        let store = PrivateWorkspaceStore(repositoryRoot: temporaryRoot())
        var note = FigureNote(
            id: "note", caseId: "case-1", caseRevision: "r1", asset: "asset-1",
            pin: Pin(x: 0.25, y: 0.75), text: "text", updatedAt: "2026-12-03T01:00:00Z"
        )
        try store.upsertFigureNote(note)
        note.asset = "different-asset"
        XCTAssertThrowsError(try store.upsertFigureNote(note)) { error in
            XCTAssertEqual(error as? PrivateWorkspaceStoreError, .immutableAnchorChanged("note"))
        }
    }

    func testStructuredRecordsSupportCreateUpdateDelete() throws {
        let store = PrivateWorkspaceStore(repositoryRoot: temporaryRoot())
        let now = "2026-12-03T01:00:00Z"
        try store.upsertBrainstorm(Brainstorm(id: "b", title: "First", bodyMarkdown: "body", updatedAt: now))
        try store.upsertBrainstorm(Brainstorm(id: "b", title: "Second", bodyMarkdown: "body", updatedAt: now))
        try store.upsertTopic(
            Topic(
                id: "t", title: "Topic", question: "Question", caseIds: ["a", "b"],
                brainstormMarkdown: "notes", updatedAt: now))
        try store.upsertAgentRound(
            AgentRound(id: "a", title: "Round", exportedMarkdown: "pack", updatedAt: now))
        try store.upsertObsidianCandidate(
            ObsidianCandidate(id: "o", title: "Candidate", bodyMarkdown: "draft", updatedAt: now))
        XCTAssertEqual(try store.read().brainstorms.first?.title, "Second")
        try store.deleteBrainstorm(id: "b")
        try store.deleteTopic(id: "t")
        try store.deleteAgentRound(id: "a")
        try store.deleteObsidianCandidate(id: "o")
        let result = try store.read()
        XCTAssertTrue(result.brainstorms.isEmpty && result.topics.isEmpty)
        XCTAssertTrue(result.agentRounds.isEmpty && result.obsidianCandidates.isEmpty)
    }

    func testAgentRoundExportSnapshotCannotBeRewritten() throws {
        let store = PrivateWorkspaceStore(repositoryRoot: temporaryRoot())
        let now = "2026-12-03T01:00:00Z"
        let original = AgentRound(
            id: "round", title: "Round", exportedMarkdown: "immutable pack", updatedAt: now
        )
        try store.upsertAgentRound(original)
        var reviewed = original
        reviewed.results = [AgentResult(id: "result", text: "finding", status: .adopted)]
        try store.upsertAgentRound(reviewed)
        XCTAssertEqual(try store.read().agentRounds[0].results, reviewed.results)

        var rewritten = reviewed
        rewritten.exportedMarkdown = "different pack"
        XCTAssertThrowsError(try store.upsertAgentRound(rewritten)) { error in
            XCTAssertEqual(
                error as? PrivateWorkspaceStoreError,
                .immutableAgentRoundSnapshot("round")
            )
        }
    }

    func testCatalogRevisionAndRemovalSnapshotPriorRecordsOnce() throws {
        let store = PrivateWorkspaceStore(repositoryRoot: temporaryRoot())
        let first = researchCase(revision: "r1", title: "First")
        var second = first
        second.revision = "r2"
        second.title = "Second"
        try store.synchronizeCatalog([first], capturedAt: "2026-12-03T01:00:00Z")
        try store.synchronizeCatalog([second], capturedAt: "2026-12-03T02:00:00Z")
        try store.synchronizeCatalog([second], capturedAt: "2026-12-03T03:00:00Z")
        try store.synchronizeCatalog([], capturedAt: "2026-12-03T04:00:00Z")
        try store.synchronizeCatalog([], capturedAt: "2026-12-03T05:00:00Z")
        let snapshots = try store.read().snapshots
        XCTAssertEqual(snapshots.map(\.record), [first, second])
        XCTAssertEqual(snapshots.map(\.reason), [.revised, .removed])
    }

    func testDuplicateCatalogIDThrowsInsteadOfTrapping() throws {
        let store = PrivateWorkspaceStore(repositoryRoot: temporaryRoot())
        let item = researchCase(revision: "r1", title: "First")
        XCTAssertThrowsError(try store.synchronizeCatalog([item, item])) { error in
            XCTAssertEqual(error as? PrivateWorkspaceStoreError, .duplicateCaseID(item.id))
        }
    }

    private func temporaryRoot() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MKTHOTCore-StorageTests-\(UUID().uuidString)", isDirectory: true)
        roots.append(url)
        return url
    }

    private func researchCase(revision: String, title: String) -> ResearchCase {
        ResearchCase(
            id: "case-1", title: title, dek: "dek", question: "question",
            sections: [], sources: [], channels: [], openQuestions: [], visualReferences: [],
            revision: revision
        )
    }
}
