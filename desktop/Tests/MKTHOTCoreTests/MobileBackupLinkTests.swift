import Foundation
import XCTest

@testable import MKTHOTCore

final class MobileBackupLinkTests: XCTestCase {
    func testDigestedMobileMarkerPointsToCollectedItemWithoutDanglingLink() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let itemID = "手机/条目"
        let item = CollectedItem(
            itemId: itemID, caseId: "case", figureNumber: 1, kind: .both,
            updatedAt: "2026-01-02T00:00:00Z", withdrawn: false)
        let marker = "mobile/\(itemID.utf8.count):\(itemID)/\(item.updatedAt)"
        let workspace = PrivateWorkspace(
            collectedItems: [item], readIds: [marker], catalog: [makeCase()])

        let report = try fixture.restore(workspace)

        XCTAssertFalse(report.danglingLinks.contains { $0.owner == "readIds" })
    }

    func testMissingItemAndMalformedMobileReadMarkersRemainVisible() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let report = try fixture.restore(PrivateWorkspace(readIds: [
            "mobile/3:a/b/2026-01-01T00:00:00Z",
            "mobile/9:broken/2026-01-01T00:00:00Z",
            "mobile/3:a/b/",
        ]))
        let links = report.danglingLinks.filter { $0.owner == "readIds" }
        XCTAssertEqual(links.count, 3)
        XCTAssertTrue(links.contains { $0.reference == "collectedItem:a/b" })
        XCTAssertEqual(links.filter { $0.reference.hasPrefix("record:") }.count, 2)
    }

    func testCollectedItemFigureNumberOutsideCaseRangeIsReported() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let item = CollectedItem(
            itemId: "future", caseId: "case", figureNumber: 2, kind: .deepDive,
            updatedAt: "2026-01-02T00:00:00Z", withdrawn: false)
        let workspace = PrivateWorkspace(collectedItems: [item], catalog: [makeCase()])

        let report = try fixture.restore(workspace)

        XCTAssertTrue(report.danglingLinks.contains {
            $0.owner == "collectedItem:future" && $0.reference == "figureNumber:case:2"
        })
    }

    private func makeCase() -> ResearchCase {
        ResearchCase(
            id: "case", title: "Case", dek: "Dek", question: "Question",
            sections: [], sources: [], channels: [], openQuestions: [],
            visualReferences: [
                .init(
                    label: "Figure", observation: "Observation", url: "", sourcePageUrl: "",
                    asset: "one.png", sha256: "", displayRights: "", observedAt: "")
            ], revision: "r1")
    }

    private struct Fixture {
        let root: URL
        let backup: URL
        let target: URL

        init() throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("mkthot-mobile-backup-\(UUID().uuidString)", isDirectory: true)
            backup = root.appendingPathComponent("backup.json")
            target = root.appendingPathComponent("target", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        }

        func restore(_ workspace: PrivateWorkspace) throws -> BackupRestoreReport {
            try BackupManager.export(workspace, to: backup)
            return try BackupManager.restore(
                from: backup, into: PrivateWorkspaceStore(repositoryRoot: target))
        }

        func remove() {
            try? FileManager.default.removeItem(at: root)
        }
    }
}
