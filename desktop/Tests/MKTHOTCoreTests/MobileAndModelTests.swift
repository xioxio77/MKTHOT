import Foundation
import XCTest

@testable import MKTHOTCore

final class MobileAndModelTests: XCTestCase {
    private let first = "2026-01-02T00:00:00Z"
    private let second = "2026-01-02T00:00:01.123Z"
    private let third = "2026-01-02T00:00:01.123000001Z"

    private func withStore(_ test: (PrivateWorkspaceStore) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try test(PrivateWorkspaceStore(repositoryRoot: root))
    }

    private func item(
        _ time: String, note: String? = "观察", id: String = "clip",
        kind: MobileKind = .both, withdrawn: Bool = false, figureNumber: Int? = nil
    ) -> MobileItem {
        MobileItem(
            itemId: id, caseId: "case", asset: "fig-1", figureNumber: figureNumber, kind: kind,
            note: note, updatedAt: time, withdrawn: withdrawn)
    }

    private func data(_ items: [MobileItem]) throws -> Data {
        try JSONEncoder().encode(MobileHandoff(exportedAt: second, items: items))
    }

    func testMobileDemoWireFormatAndNullableFields() throws {
        let wire = """
            {"schemaVersion":"mkthot-mobile-handoff-1","exportedAt":"2026-01-02T00:00:00Z","deviceLabel":"mobile-web",
            "items":[{"itemId":"n","caseId":"c","asset":null,"figureNumber":2,"kind":"note","note":"留一句","updatedAt":"2026-01-02T08:00:00+08:00","withdrawn":false},
                     {"itemId":"q","caseId":"c","figureNumber":null,"kind":"deep-dive","updatedAt":"2026-01-02T00:00:00Z","withdrawn":false}]}
            """
        let handoff = try JSONDecoder().decode(MobileHandoff.self, from: Data(wire.utf8))
        XCTAssertEqual(handoff.items.map(\.kind), [.note, .deepDive])
        XCTAssertNil(handoff.items[0].asset)
        XCTAssertEqual(handoff.items[0].figureNumber, 2)
        XCTAssertNil(handoff.items[1].figureNumber)
        XCTAssertNil(handoff.items[1].note)
        XCTAssertEqual(
            try JSONDecoder().decode(MobileHandoff.self, from: JSONEncoder().encode(handoff)), handoff)
        try withStore { store in
            let file = store.repositoryRoot.appendingPathComponent("from-web.json")
            try Data(wire.utf8).write(to: file)
            XCTAssertEqual(try MobileHandoffImporter.importFile(file, into: store).inserted, 2)
            XCTAssertEqual(try store.read().collectedItems.first?.figureNumber, 2)
        }
    }

    func testReplayEditWithdrawalAndLateDelivery() throws {
        try withStore { store in
            let original = item(first)
            let edited = item(second, note: "改过的观察", kind: .note)
            let gone = item(third, note: nil, kind: .note, withdrawn: true)
            XCTAssertEqual(try MobileHandoffImporter.importData(data([original]), into: store).inserted, 1)
            XCTAssertEqual(try MobileHandoffImporter.importData(data([original]), into: store).unchanged, 1)
            XCTAssertEqual(try MobileHandoffImporter.importData(data([edited]), into: store).updated, 1)
            XCTAssertEqual(try MobileHandoffImporter.importData(data([gone]), into: store).updated, 1)
            XCTAssertEqual(try MobileHandoffImporter.importData(data([gone]), into: store).unchanged, 1)
            XCTAssertEqual(try MobileHandoffImporter.importData(data([edited]), into: store).stale, 1)
            let records = try PrivateWorkspaceStore(repositoryRoot: store.repositoryRoot).read()
                .collectedItems
            XCTAssertEqual(records.count, 1)
            XCTAssertTrue(records[0].withdrawn)
            XCTAssertEqual(records[0].editHistory, [original, edited])
            let restored = item("2026-01-03T00:00:00Z", note: "继续")
            XCTAssertEqual(try MobileHandoffImporter.importData(data([restored]), into: store).updated, 1)
            XCTAssertEqual(try store.read().collectedItems[0].editHistory.last, gone)
        }
    }

    func testFigureNumberParticipatesInHistoryAndEqualTimeConflicts() throws {
        try withStore { store in
            let firstFigure = item(first, figureNumber: 1)
            let secondFigure = item(second, figureNumber: 2)
            XCTAssertEqual(
                try MobileHandoffImporter.importData(data([firstFigure]), into: store).inserted, 1)
            XCTAssertEqual(
                try MobileHandoffImporter.importData(data([secondFigure]), into: store).updated, 1)
            let collected = try XCTUnwrap(store.read().collectedItems.first)
            XCTAssertEqual(collected.figureNumber, 2)
            XCTAssertEqual(collected.editHistory, [firstFigure])

            let conflicting = item(second, figureNumber: 1)
            XCTAssertThrowsError(
                try MobileHandoffImporter.importData(data([conflicting]), into: store))
            XCTAssertEqual(try store.read().collectedItems.first, collected)
        }
    }

    func testTombstoneBeforeOriginalAndEqualInstantInDifferentZones() throws {
        try withStore { store in
            let gone = item(second, withdrawn: true)
            try MobileHandoffImporter.importData(data([gone]), into: store)
            XCTAssertEqual(try MobileHandoffImporter.importData(data([item(first)]), into: store).stale, 1)
            let same = item("2026-01-02T08:00:01.123000+08:00", withdrawn: true)
            XCTAssertEqual(try MobileHandoffImporter.importData(data([same]), into: store).unchanged, 1)
            let touch = item(third, withdrawn: true)
            try MobileHandoffImporter.importData(data([touch]), into: store)
            XCTAssertTrue(try store.read().collectedItems[0].editHistory.isEmpty)
            XCTAssertEqual(try store.read().collectedItems[0].updatedAt, third)
        }
    }

    func testConflictingPackageRollsBackEveryItem() throws {
        try withStore { store in
            let original = item(first)
            try MobileHandoffImporter.importData(data([original]), into: store)
            let before = try store.read()
            let unrelated = item(second, id: "other")
            var changedIdentity = item(second)
            changedIdentity.caseId = "different"
            for bad in [
                [unrelated, item(first, note: "冲突")], [unrelated, changedIdentity],
                [unrelated, unrelated],
            ] {
                XCTAssertThrowsError(try MobileHandoffImporter.importData(data(bad), into: store))
                XCTAssertEqual(try store.read(), before)
            }
        }
    }

    func testInvalidProtocolFieldsAndTimestampsAreRejected() throws {
        let base = try XCTUnwrap(JSONSerialization.jsonObject(with: data([item(first)])) as? [String: Any])
        var invalid = [[String: Any]]()
        for (key, value) in [
            ("schemaVersion", "2"), ("deviceLabel", "other"), ("extra", "data"),
            ("exportedAt", "2026-01-02"), ("exportedAt", "2025-02-29T00:00:00Z"),
        ] {
            var envelope = base
            envelope[key] = value
            invalid.append(envelope)
        }
        let original = try XCTUnwrap((base["items"] as? [[String: Any]])?.first)
        let substitutions: [(String, Any?)] = [
            ("withdrawn", nil), ("asset", 42), ("kind", "deepDive"),
            ("itemId", "  "), ("caseId", ""), ("other", true),
            ("updatedAt", "2026-01-02T00:00:00"), ("withdrawn", "false"),
            ("figureNumber", 0), ("figureNumber", -1),
            ("figureNumber", 1.5), ("figureNumber", "2"),
        ]
        for (key, value) in substitutions {
            var bad = original
            bad[key] = value
            var envelope = base
            envelope["items"] = [bad]
            invalid.append(envelope)
        }
        try withStore { store in
            for bad in invalid {
                let input = try JSONSerialization.data(withJSONObject: bad)
                XCTAssertThrowsError(try MobileHandoffImporter.importData(input, into: store))
            }
            XCTAssertEqual(try store.read(), PrivateWorkspace())
        }
    }

    func testFigureNumberUsesDedicatedValidationError() throws {
        let base = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data([item(first)])) as? [String: Any])
        var entry = try XCTUnwrap((base["items"] as? [[String: Any]])?.first)
        entry["figureNumber"] = 0
        var envelope = base
        envelope["items"] = [entry]
        let invalid = try JSONSerialization.data(withJSONObject: envelope)
        XCTAssertThrowsError(try JSONDecoder().decode(MobileHandoff.self, from: invalid)) {
            XCTAssertEqual($0 as? ContractError, .invalid("mobile item figureNumber"))
        }
    }

    func testOriginalsAndPrivateContractsRoundTrip() throws {
        let originals = OriginalIndex(
            captures: [
                .init(id: "photo", kind: .photo, path: "/sample/photo.jpg"),
                .init(id: "capture", kind: .screenshot, path: "/sample/screen.png"),
            ],
            videos: [
                .init(
                    id: "film", title: "样片", url: "https://example.invalid/film",
                    cover: "photo", timepoints: [.init(seconds: 1.5, note: "切镜")])
            ])
        let note = FigureNote(
            id: "f", caseId: "a", caseRevision: "r1", asset: "fig1",
            pin: .init(x: 0, y: 1), text: "边缘", updatedAt: first)
        let highlight = TextHighlight(
            id: "h", caseId: "a", caseRevision: "r1", sectionIndex: 0,
            quote: "文字", occurrence: 1, comment: "第二处", updatedAt: first)
        let topics = [
            Topic(
                id: "t", title: "两案", question: "为何？", caseIds: ["a", "b"],
                pairs: [.init(a: "a", b: "b", judgment: "有差异")],
                brainstormMarkdown: "比较", updatedAt: first)
        ]
        let round = AgentRound(
            id: "r", title: "一轮", exportedMarkdown: "快照",
            results: [
                .init(id: "one", text: "保留", status: .adopted),
                .init(id: "two", text: "待核"), .init(id: "three", text: "驳回", status: .rejected),
            ],
            updatedAt: first)
        let workspace = PrivateWorkspace(
            originals: originals,
            lastSession: .init(
                caseId: "a", caseRevision: "r1", asset: "fig1", figureNumber: 1,
                sectionIndex: 0, paragraphIndex: 1, scrollAnchor: "p2", draft: "未存"),
            figureNotes: [note], textHighlights: [highlight], topics: topics, agentRounds: [round])
        try workspace.validate()
        XCTAssertEqual(
            try JSONDecoder().decode(PrivateWorkspace.self, from: JSONEncoder().encode(workspace)), workspace)
        XCTAssertEqual(
            try JSONDecoder().decode(OriginalIndex.self, from: JSONEncoder().encode(originals)), originals)
    }

    func testInvalidPrivateTransactionPreservesLastGoodState() throws {
        try withStore { store in
            let valid = Topic(
                id: "t", title: "两案", question: "差异？", caseIds: ["a", "b"],
                pairs: [.init(a: "a", b: "b", judgment: "不同")], brainstormMarkdown: "", updatedAt: first)
            try store.upsertTopic(valid)
            let before = try store.read()
            XCTAssertThrowsError(try store.transaction { $0.topics[0].caseIds = ["a", "a"] })
            XCTAssertThrowsError(try store.transaction { $0.topics[0].pairs[0].b = "other" })
            XCTAssertThrowsError(
                try store.transaction {
                    $0.figureNotes = [
                        .init(
                            id: "n", caseId: "a", caseRevision: "r1", asset: "f",
                            pin: .init(x: -0.01, y: 0), text: "x", updatedAt: first)
                    ]
                })
            XCTAssertThrowsError(
                try store.transaction {
                    $0.originals.videos = [.init(id: "bad", title: "local", url: "file:///etc/hosts")]
                })
            XCTAssertEqual(try store.read(), before)
        }
    }
}
