import Foundation
import XCTest

@testable import MKTHOTCore

final class ExportBackupTests: XCTestCase {
    func testAgentResultParserSplitsParagraphsAndMarkdownLists() {
        let response = """
        # Review

        First finding with
        supporting context.

        - Second finding
        3. Third finding
        - Second finding
        """

        XCTAssertEqual(
            AgentResultParser.parse(response),
            ["First finding with\nsupporting context.", "Second finding", "Third finding"]
        )
        XCTAssertEqual(AgentResultParser.parse("  \n# empty"), [])
        XCTAssertEqual(AgentResultParser.parse("1、第一条\r\n  补充依据\r\n2）第二条\n\n#品牌 仍需复核"),
                       ["第一条\n补充依据", "第二条", "#品牌 仍需复核"])
    }

    func testAgentRoundOwnershipAndSelectionDecodeRemainBackwardCompatible() throws {
        let legacyRound = try JSONDecoder().decode(
            AgentRound.self,
            from: Data(#"{"id":"r","title":"Legacy","exportedMarkdown":"pack","results":[],"updatedAt":"2026-01-01T00:00:00Z"}"#.utf8)
        )
        XCTAssertNil(legacyRound.ownerCaseId)
        XCTAssertNil(legacyRound.ownerTopicId)

        let caseRound = AgentRound(
            id: "case-round", title: "Case", ownerCaseId: "case-a",
            exportedMarkdown: "pack", updatedAt: "2026-01-01T00:00:00Z")
        XCTAssertEqual(try JSONDecoder().decode(AgentRound.self, from: JSONEncoder().encode(caseRound)), caseRound)

        let legacySelection = try JSONDecoder().decode(AgentPackSelection.self, from: Data("{}".utf8))
        XCTAssertEqual(legacySelection, AgentPackSelection())
    }

    func testSameCaseDifferentAssetsCanBeStoredAndExported() throws {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkthot-same-case-topic-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let store = PrivateWorkspaceStore(repositoryRoot: temporary)
        let pair = TopicPair(
            a: "case-a", b: "case-a", aAsset: "front.jpg", bAsset: "detail.jpg",
            judgment: "同一案例的两幅物料形成递进。")
        let topic = Topic(
            id: "same-case", title: "同案双图", question: "两幅图如何协作？",
            caseIds: ["case-a"], pairs: [pair], brainstormMarkdown: "",
            updatedAt: "2026-12-03T00:00:00Z")

        try store.upsertTopic(topic)
        let workspace = try store.read()
        XCTAssertEqual(workspace.topics, [topic])

        let result = AgentPackExporter.export(
            workspace: workspace,
            selection: AgentPackSelection(
                topicPairs: [
                    .init(
                        topicId: topic.id, a: "case-a", b: "case-a",
                        aAsset: "front.jpg", bAsset: "detail.jpg")
                ]))
        XCTAssertTrue(result.unresolvedSelections.isEmpty)
        XCTAssertTrue(result.markdown.contains("case-a · front.jpg vs case-a · detail.jpg"))
        XCTAssertTrue(result.markdown.contains(pair.judgment))

        for invalidAssets: (String?, String?) in [(nil, nil), ("front.jpg", nil), ("front.jpg", "front.jpg")] {
            var invalid = topic
            invalid.pairs[0].aAsset = invalidAssets.0
            invalid.pairs[0].bAsset = invalidAssets.1
            XCTAssertThrowsError(try store.upsertTopic(invalid))
        }
        XCTAssertEqual(try store.read().topics, [topic])
    }

    func testAgentAndObsidianExportsUseExplicitAllowLists() throws {
        let visible = FigureNote(
            id: "visible-note", caseId: "case-a", caseRevision: "r1",
            asset: "private-filename.jpg", text: "VISIBLE NOTE",
            editHistory: [
                NoteEdit(
                    text: "PRIVATE OLD EDIT MUST NOT LEAK", withdrawn: false,
                    updatedAt: "2026-12-02T00:00:00Z")
            ],
            updatedAt: "2026-12-03T00:00:00Z"
        )
        let privateNote = FigureNote(
            id: "private-note", caseId: "case-a", caseRevision: "r1",
            asset: "asset-private", text: "PRIVATE NOTE MUST NOT LEAK", updatedAt: "2026-12-03T00:00:00Z"
        )
        let topic = Topic(
            id: "topic-a", title: "Pair study", question: "Which works?", caseIds: ["case-a", "case-b"],
            pairs: [
                TopicPair(a: "case-a", b: "case-b", judgment: "VISIBLE JUDGMENT"),
                TopicPair(a: "case-b", b: "case-a", judgment: "PRIVATE JUDGMENT MUST NOT LEAK"),
            ], brainstormMarkdown: "PRIVATE TOPIC BRAINSTORM MUST NOT LEAK", updatedAt: "2026-12-03T00:00:00Z"
        )
        let visibleCandidate = ObsidianCandidate(
            id: "visible-candidate", title: "Visible draft", bodyMarkdown: "VISIBLE DRAFT",
            updatedAt: "2026-12-03T00:00:00Z"
        )
        let privateCandidate = ObsidianCandidate(
            id: "private-candidate", title: "Private draft", bodyMarkdown: "PRIVATE DRAFT MUST NOT LEAK",
            updatedAt: "2026-12-03T00:00:00Z"
        )
        var workspace = PrivateWorkspace()
        workspace.catalog = [makeCase(id: "case-a", asset: "selected.jpg")]
        workspace.figureNotes = [visible, privateNote]
        workspace.brainstorms = [
            Brainstorm(
                id: "visible-idea", title: "Visible idea", bodyMarkdown: "VISIBLE IDEA",
                editHistory: [
                    BrainstormEdit(
                        title: "Old private title", bodyMarkdown: "PRIVATE OLD IDEA MUST NOT LEAK",
                        withdrawn: false, updatedAt: "2026-12-02T00:00:00Z")
                ], updatedAt: "2026-12-03T00:00:00Z"),
            Brainstorm(
                id: "withdrawn-idea", title: "Withdrawn", bodyMarkdown: "WITHDRAWN IDEA MUST NOT LEAK",
                withdrawn: true, updatedAt: "2026-12-03T00:00:00Z"),
        ]
        workspace.topics = [topic]
        workspace.obsidianCandidates = [visibleCandidate, privateCandidate]

        let agent = AgentPackExporter.export(
            workspace: workspace,
            selection: AgentPackSelection(
                assets: [AgentAssetSelection(caseId: "case-a", caseRevision: "r1", asset: "selected.jpg")],
                figureNoteIds: [visible.id],
                brainstormIds: ["visible-idea"],
                topicPairs: [AgentTopicPairSelection(topicId: topic.id, a: "case-a", b: "case-b")]
            )
        )
        XCTAssertTrue(agent.markdown.contains("VISIBLE NOTE"))
        XCTAssertTrue(agent.markdown.contains("VISIBLE JUDGMENT"))
        XCTAssertTrue(agent.markdown.contains("VISIBLE IDEA"))
        XCTAssertFalse(agent.markdown.contains("PRIVATE NOTE MUST NOT LEAK"))
        XCTAssertFalse(agent.markdown.contains("PRIVATE JUDGMENT MUST NOT LEAK"))
        XCTAssertFalse(agent.markdown.contains("PRIVATE TOPIC BRAINSTORM MUST NOT LEAK"))
        XCTAssertFalse(agent.markdown.contains("PRIVATE OLD EDIT MUST NOT LEAK"))
        XCTAssertFalse(agent.markdown.contains("PRIVATE OLD IDEA MUST NOT LEAK"))
        XCTAssertFalse(agent.markdown.contains("private-filename.jpg"))
        XCTAssertFalse(agent.markdown.contains("Pair study"))
        XCTAssertTrue(agent.markdown.contains("Selected visual"))
        XCTAssertTrue(agent.markdown.contains("https://source.example/item"))

        let withdrawn = AgentPackExporter.export(
            workspace: workspace,
            selection: AgentPackSelection(brainstormIds: ["withdrawn-idea"])
        )
        XCTAssertEqual(withdrawn.unresolvedSelections, ["brainstorm:withdrawn-idea"])
        XCTAssertFalse(withdrawn.markdown.contains("WITHDRAWN IDEA MUST NOT LEAK"))

        let obsidian = ObsidianDraftExporter.export(workspace: workspace, candidateIds: [visibleCandidate.id])
        XCTAssertTrue(obsidian.markdown.contains("VISIBLE DRAFT"))
        XCTAssertFalse(obsidian.markdown.contains("PRIVATE DRAFT MUST NOT LEAK"))

        let ambiguousTopic = Topic(
            id: "ambiguous", title: "PRIVATE AMBIGUOUS TITLE", question: "q", caseIds: ["case-a", "case-b"],
            pairs: [
                TopicPair(a: "case-a", b: "case-b", judgment: "first private"),
                TopicPair(a: "case-a", b: "case-b", judgment: "second private"),
            ], brainstormMarkdown: "", updatedAt: "2026-12-03T00:00:00Z"
        )
        workspace.topics = [ambiguousTopic]
        let ambiguous = AgentPackExporter.export(
            workspace: workspace,
            selection: AgentPackSelection(topicPairs: [.init(topicId: "ambiguous", a: "case-a", b: "case-b")])
        )
        XCTAssertEqual(ambiguous.unresolvedSelections, ["topicPair:ambiguous:case-a:case-b"])
        XCTAssertFalse(ambiguous.markdown.contains("first private"))
        XCTAssertFalse(ambiguous.markdown.contains("PRIVATE AMBIGUOUS TITLE"))

        let exportRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkthot-obsidian-export-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: exportRoot) }
        let store = PrivateWorkspaceStore(repositoryRoot: exportRoot)
        let written = try ObsidianDraftExporter.write(obsidian, to: store)
        XCTAssertEqual(written.deletingLastPathComponent().lastPathComponent, "exports")
        XCTAssertTrue(written.path.hasPrefix(store.privateDirectory.path + "/exports/"))
        XCTAssertEqual(try String(contentsOf: written, encoding: .utf8), obsidian.markdown)
    }

    func testBackupRestoreMergesMissingRecordsAndReportsConflictsAndDanglingLinks() throws {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkthot-export-backup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let root = temporary.appendingPathComponent("repository", isDirectory: true)
        let store = PrivateWorkspaceStore(repositoryRoot: root)
        let timestamp = "2026-12-03T00:00:00Z"
        let local = FigureNote(
            id: "same-id", caseId: "missing-case", caseRevision: "r1",
            asset: "missing-asset", text: "keep local", updatedAt: timestamp
        )
        try store.transaction { $0.figureNotes = [local] }

        let incomingConflict = FigureNote(
            id: "same-id", caseId: "missing-case", caseRevision: "r1",
            asset: "missing-asset", text: "do not overwrite", updatedAt: timestamp
        )
        let incomingNew = FigureNote(
            id: "new-id", caseId: "missing-case", caseRevision: "r1",
            asset: "missing-asset", text: "import me", updatedAt: timestamp
        )
        let mobileHistory = MobileItem(
            itemId: "mobile-a", caseId: "missing-case", figureNumber: 1, kind: .note,
            note: "old mobile note", updatedAt: timestamp, withdrawn: false
        )
        var incoming = PrivateWorkspace()
        incoming.figureNotes = [incomingConflict, incomingNew]
        incoming.collectedItems = [
            CollectedItem(
                itemId: "mobile-a", caseId: "missing-case", figureNumber: 2, kind: .both,
                note: "current mobile note", updatedAt: timestamp, withdrawn: false,
                editHistory: [mobileHistory]
            )
        ]
        incoming.originals.files = [
            OriginalFile(id: "missing-file", path: temporary.appendingPathComponent("does-not-exist").path)
        ]
        incoming.legacyRecords = [LegacyRecordGroup(id: "archived-root", items: [.string("preserved")])]

        let backupURL = temporary.appendingPathComponent("backup.json")
        let sourceStore = PrivateWorkspaceStore(
            repositoryRoot: temporary.appendingPathComponent("backup-source"))
        try sourceStore.transaction { $0 = incoming }
        try BackupManager.export(from: sourceStore, to: backupURL)
        let emptyRestore = PrivateWorkspaceStore(
            repositoryRoot: temporary.appendingPathComponent("empty-restore"))
        _ = try BackupManager.restore(from: backupURL, into: emptyRestore)
        XCTAssertEqual(try emptyRestore.read(), incoming)
        let preview = try BackupManager.preview(from: backupURL, into: store)
        XCTAssertEqual(try store.read().figureNotes, [local])
        let conflict = try XCTUnwrap(preview.report.conflicts.first { $0.collection == "figureNotes" && $0.id == local.id })
        XCTAssertEqual(conflict.differences, ["text\n本机　keep local\n备份　do not overwrite"])
        try store.setRead(true, recordID: "concurrent")
        XCTAssertThrowsError(try BackupManager.restore(preview, into: store))
        let report = try BackupManager.restore(from: backupURL, into: store)
        let restored = try store.read()

        XCTAssertEqual(restored.figureNotes.first(where: { $0.id == "same-id" })?.text, "keep local")
        XCTAssertEqual(restored.figureNotes.first(where: { $0.id == "new-id" })?.text, "import me")
        XCTAssertEqual(restored.collectedItems.first?.editHistory, [mobileHistory])
        XCTAssertEqual(restored.collectedItems.first?.figureNumber, 2)
        XCTAssertEqual(restored.legacyRecords, incoming.legacyRecords)
        XCTAssertTrue(report.conflicts.contains(conflict))
        XCTAssertTrue(report.danglingLinks.contains { $0.reference == "case:missing-case" })
        XCTAssertTrue(report.danglingLinks.contains { $0.reference.hasPrefix("localPath:") })
    }

    func testInvalidBackupFailsBeforeMutatingDestination() throws {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkthot-invalid-backup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let store = PrivateWorkspaceStore(repositoryRoot: temporary.appendingPathComponent("repository"))
        let local = FigureNote(
            id: "local", caseId: "case", caseRevision: "r1", asset: "asset",
            text: "must remain", updatedAt: "2026-12-03T00:00:00Z"
        )
        try store.transaction { $0.figureNotes = [local] }
        var invalid = PrivateWorkspace()
        invalid.schemaVersion = "future-unknown-version"
        invalid.figureNotes = [
            FigureNote(
                id: "incoming", caseId: "case", caseRevision: "r1", asset: "asset",
                text: "must not import", updatedAt: "2026-12-03T00:00:00Z"
            )
        ]
        let backupURL = temporary.appendingPathComponent("invalid.json")
        try AtomicJSONStore.write(invalid, to: backupURL)

        XCTAssertThrowsError(try BackupManager.restore(from: backupURL, into: store))
        XCTAssertEqual(try store.read().figureNotes, [local])
    }

    func testBackupRejectsUnknownCollectedItemFieldsBeforeMutatingDestination() throws {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkthot-strict-collected-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let store = PrivateWorkspaceStore(repositoryRoot: temporary.appendingPathComponent("repository"))
        let local = CollectedItem(
            itemId: "local", caseId: "case", figureNumber: 1, kind: .note,
            updatedAt: "2026-12-03T00:00:00Z", withdrawn: false)
        try store.transaction { $0.collectedItems = [local] }

        let incoming = PrivateWorkspace(collectedItems: [
            CollectedItem(
                itemId: "incoming", caseId: "case", figureNumber: 2, kind: .both,
                updatedAt: "2026-12-03T01:00:00Z", withdrawn: false)
        ])
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(incoming)) as? [String: Any])
        var collected = try XCTUnwrap(object["collectedItems"] as? [[String: Any]])
        collected[0]["futureField"] = true
        object["collectedItems"] = collected
        let file = temporary.appendingPathComponent("unknown-collected.json")
        try JSONSerialization.data(withJSONObject: object).write(to: file)

        XCTAssertThrowsError(try BackupManager.restore(from: file, into: store)) {
            XCTAssertEqual($0 as? ContractError, .invalid("unknown mobile handoff field"))
        }
        XCTAssertEqual(try store.read().collectedItems, [local])
    }

    func testFullBackupReopensEveryCollectionIncludingOldTextAnchors() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let attachment = root.appendingPathComponent("attachment.docx")
        try Data().write(to: attachment)
        let timestamp = "2026-01-02T00:00:00Z"
        var old = makeCase(id: "a", asset: "old.png")
        old.revision = nil
        old.sections = [.init(title: "Section", paragraphs: ["old quote twice: quote"], sourceIds: [])]
        let revision = try old.anchorRevision()
        let mobile = CollectedItem(
            itemId: "m", caseId: "a", kind: .deepDive,
            updatedAt: timestamp, withdrawn: false)
        let originals = OriginalIndex(
            articles: [
                .init(id: "doc", title: "Original", body: ["p"], localFileId: "source", imageIds: ["image"])
            ],
            images: [.init(id: "image", archive: attachment.path, member: "word/media/image1.png")],
            files: [.init(id: "source", path: attachment.path)],
            captures: [.init(id: "photo", kind: .photo, path: attachment.path)],
            videos: [.init(id: "v", title: "Film", url: "https://example.invalid/v")])
        let entire = PrivateWorkspace(
            originals: originals,
            lastSession: .init(
                caseId: "a", caseRevision: revision, sectionIndex: 0, paragraphIndex: 0, draft: "Draft"),
            figureNotes: [
                .init(
                    id: "n", caseId: "a", caseRevision: revision, asset: "old.png", text: "Note",
                    updatedAt: timestamp)
            ],
            textHighlights: [
                .init(
                    id: "h", caseId: "a", caseRevision: revision, sectionIndex: 0, quote: "quote",
                    occurrence: 1, comment: "Second occurrence", linkedAsset: "old.png", updatedAt: timestamp)
            ],
            brainstorms: [
                .init(
                    id: "b", title: "Idea", bodyMarkdown: "Idea", caseIds: ["a"], assets: ["photo", "v"],
                    collectedItemIds: ["m"], updatedAt: timestamp)
            ],
            topics: [
                .init(
                    id: "t", title: "Pair", question: "Why?", caseIds: ["a", "b"], brainstormMarkdown: "",
                    updatedAt: timestamp)
            ],
            agentRounds: [
                .init(
                    id: "r", title: "Round", exportedMarkdown: "Snapshot",
                    results: [.init(id: "answer", text: "Text", status: .rejected)], updatedAt: timestamp)
            ],
            obsidianCandidates: [
                .init(id: "o", title: "Draft", bodyMarkdown: "Remember", caseIds: ["a"], updatedAt: timestamp)
            ],
            collectedItems: [mobile], readIds: ["doc"], legacyImports: ["records:test"],
            legacyRecords: [.init(id: "legacy", items: [.integer(3)], sourceWasArray: false)],
            catalog: [makeCase(id: "a", asset: "new.png"), makeCase(id: "b", asset: "b.png")],
            snapshots: [.init(id: "s", record: old, reason: .revised, capturedAt: timestamp)])
        let file = root.appendingPathComponent("full.json")
        try BackupManager.export(entire, to: file)
        let target = root.appendingPathComponent("target")
        let report = try BackupManager.restore(
            from: file, into: PrivateWorkspaceStore(repositoryRoot: target))
        XCTAssertEqual(report.conflicts, [])
        XCTAssertEqual(report.danglingLinks, [])
        XCTAssertEqual(try PrivateWorkspaceStore(repositoryRoot: target).read(), entire)
    }

    private func makeCase(id: String, asset: String) -> ResearchCase {
        ResearchCase(
            id: id, title: "Case", dek: "Dek", question: "Question", sections: [], sources: [], channels: [],
            openQuestions: [],
            visualReferences: [
                VisualReference(
                    label: "Selected visual", observation: "Selected observation",
                    url: "https://asset.example/item",
                    sourcePageUrl: "https://source.example/item", asset: asset, sha256: "hash",
                    displayRights: "link", observedAt: "2026-12-03T00:00:00Z"
                )
            ], revision: "r1"
        )
    }
}
