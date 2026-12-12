import Foundation
import CryptoKit
import MKTHOTCore
import XCTest
@testable import MKTHOTApp

final class WorkspaceTransferTests: XCTestCase {
    func testLegacySelectionFindsBothKnownFilesInChosenDirectory() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let imports = directory.appendingPathComponent("imports.json")
        let records = directory.appendingPathComponent("records.json")
        try Data("{}".utf8).write(to: imports)
        try Data("{}".utf8).write(to: records)

        let selection = try LegacyFileSelection.resolve([directory])

        XCTAssertEqual(selection.importsURL, imports.standardizedFileURL)
        XCTAssertEqual(selection.recordsURL, records.standardizedFileURL)
    }

    func testLegacySelectionRejectsUnknownFileAndDuplicateInput() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let unknown = directory.appendingPathComponent("backup.json")
        let recordsA = directory.appendingPathComponent("records.json")
        let secondDirectory = directory.appendingPathComponent("second", isDirectory: true)
        try FileManager.default.createDirectory(at: secondDirectory, withIntermediateDirectories: true)
        let recordsB = secondDirectory.appendingPathComponent("records.json")
        try Data("{}".utf8).write(to: unknown)
        try Data("{}".utf8).write(to: recordsA)
        try Data("{}".utf8).write(to: recordsB)

        XCTAssertThrowsError(try LegacyFileSelection.resolve([unknown])) { error in
            XCTAssertEqual(error as? WorkspaceTransferError, .unsupportedLegacySelection("backup.json"))
        }
        XCTAssertThrowsError(try LegacyFileSelection.resolve([recordsA, recordsB])) { error in
            XCTAssertEqual(error as? WorkspaceTransferError, .duplicateLegacyFile("records.json"))
        }
    }

    func testLegacyActionIsIdempotentAndReportExplainsSkippedInput() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = directory.appendingPathComponent("repository", isDirectory: true)
        let privateDirectory = directory.appendingPathComponent("private", isDirectory: true)
        try FileManager.default.createDirectory(at: repository, withIntermediateDirectories: true)
        let records = directory.appendingPathComponent("records.json")
        try Data(#"{"readIds":["legacy-read"]}"#.utf8).write(to: records)
        let store = PrivateWorkspaceStore(repositoryRoot: repository, privateDirectory: privateDirectory)
        let selection = try LegacyFileSelection.resolve([records])

        let first = try WorkspaceTransferAction.migrateLegacy(selection: selection, into: store)
        let second = try WorkspaceTransferAction.migrateLegacy(selection: selection, into: store)

        XCTAssertEqual(try store.read().readIds, ["legacy-read"])
        XCTAssertTrue(first.summary.contains("新增或映射"))
        XCTAssertTrue(second.summary.contains("幂等跳过"))
        XCTAssertTrue(second.groups.flatMap(\.rows).contains { $0.contains("已迁移过") })
    }

    func testRestoreReportListsCountsConflictsAndDanglingLinks() {
        let report = WorkspaceTransferReport.backupRestore(
            BackupRestoreReport(
                importedCounts: ["figureNotes": 2, "readIds": 1],
                conflicts: [.init(collection: "brainstorms", id: "b-1")],
                danglingLinks: [.init(owner: "figureNote:n-1", reference: "case:missing")]
            ))

        XCTAssertEqual(report.summary, "新增 3 项，冲突 1 项，断链 1 项。冲突未覆盖本机记录。")
        XCTAssertEqual(report.groups.map(\.title), ["新增明细", "冲突项（保留本机值）", "断链报告"])
        XCTAssertTrue(report.groups[1].rows.contains("brainstorms · b-1"))
        XCTAssertTrue(report.groups[2].rows.contains("figureNote:n-1 → case:missing"))
    }

    func testBackupDestinationRejectsWorkspaceLegacyContentPublicAndOriginalFiles() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = directory.appendingPathComponent("repository", isDirectory: true)
        let privateDirectory = directory.appendingPathComponent("private", isDirectory: true)
        try FileManager.default.createDirectory(at: repository, withIntermediateDirectories: true)
        let store = PrivateWorkspaceStore(repositoryRoot: repository, privateDirectory: privateDirectory)
        let original = directory.appendingPathComponent("personal.docx")
        try Data().write(to: original)
        try store.editOriginals { originals in
            originals.files = [OriginalFile(id: "doc", path: original.path)]
        }

        let unsafe = [
            store.workspaceURL,
            repository.appendingPathComponent("docs/workstation-preview/.local/imports.json"),
            repository.appendingPathComponent("app/content/research-cases/index.json"),
            repository.appendingPathComponent("app/public/assets/backup.json"),
            repository.appendingPathComponent("app/var/other/backup.json"),
            repository.appendingPathComponent("site/public/backup.json"),
            original,
        ]
        for destination in unsafe {
            XCTAssertThrowsError(
                try WorkspaceTransferAction.validateBackupDestination(destination, store: store),
                "Expected rejection for \(destination.path)"
            ) { error in
                XCTAssertNotNil(error as? WorkspaceTransferError)
            }
        }
        XCTAssertNoThrow(
            try WorkspaceTransferAction.validateBackupDestination(
                privateDirectory.appendingPathComponent("exports/backup.json"), store: store))

        let content = repository.appendingPathComponent("app/content", isDirectory: true)
        try FileManager.default.createDirectory(at: content, withIntermediateDirectories: true)
        let symlink = directory.appendingPathComponent("linked-content", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: content)
        XCTAssertThrowsError(
            try WorkspaceTransferAction.validateBackupDestination(
                symlink.appendingPathComponent("future-backup.json"), store: store))
    }

    @MainActor
    func testWorkbenchModelTransferMethodsRefreshPrivateStateAndKeepLiveCatalogSeparate() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let privateDirectory = directory.appendingPathComponent("private", isDirectory: true)
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let paths = WorkbenchPaths(environment: [
            "MKTHOT_REPOSITORY_ROOT": repository.path,
            "MKTHOT_PRIVATE_DIR": privateDirectory.path,
        ])
        let model = WorkbenchModel(paths: paths, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let liveCaseIDs = model.cases.map(\.id)
        let records = directory.appendingPathComponent("records.json")
        try Data(#"{"readIds":["legacy-ui"]}"#.utf8).write(to: records)

        model.migrateLegacyData(urls: [records])

        XCTAssertTrue(model.workspace.readIds.contains("legacy-ui"))
        XCTAssertEqual(model.transferReport?.title, "旧版数据迁移完成")

        let exported = directory.appendingPathComponent("model-backup.json")
        model.exportFullBackup(to: exported)
        XCTAssertEqual(model.transferReport?.title, "全量备份已导出")
        XCTAssertTrue(FileManager.default.fileExists(atPath: exported.path))

        let privateOnlyCase = ResearchCase(
            id: "backup-only-case", title: "仅备份案例", dek: "私人备份中的旧目录项",
            question: "不应进入实时桌面", sections: [], sources: [], channels: [],
            openQuestions: [], visualReferences: [], revision: "r1")
        let incoming = PrivateWorkspace(catalog: [privateOnlyCase])
        let incomingURL = directory.appendingPathComponent("incoming.json")
        try BackupManager.export(incoming, to: incomingURL)

        model.restoreFullBackup(from: incomingURL) { preview in
            XCTAssertEqual(preview.importedCounts["catalog"], 1)
            return false
        }
        XCTAssertFalse(model.workspace.catalog.contains { $0.id == privateOnlyCase.id })
        model.restoreFullBackup(from: incomingURL) { _ in true }

        XCTAssertEqual(model.transferReport?.title, "备份合并恢复完成")
        XCTAssertTrue(model.workspace.catalog.contains { $0.id == privateOnlyCase.id })
        XCTAssertEqual(model.cases.map(\.id), liveCaseIDs)
        XCTAssertFalse(model.cases.contains { $0.id == privateOnlyCase.id })

        let unsupported = directory.appendingPathComponent("other.json")
        try Data("{}".utf8).write(to: unsupported)
        model.errorMessage = nil
        model.migrateLegacyData(urls: [unsupported])
        XCTAssertTrue(model.errorMessage?.contains("旧版数据迁移未完成") == true)
    }

    func testExplicitRealLegacyFixturesRoundTripWithoutMutatingSources() throws {
        guard let fixturePath = ProcessInfo.processInfo.environment["MKTHOT_LEGACY_FIXTURE_DIR"] else {
            throw XCTSkip("Set MKTHOT_LEGACY_FIXTURE_DIR to run the private read-only integration check.")
        }
        let fixtures = URL(fileURLWithPath: fixturePath, isDirectory: true).standardizedFileURL
        let selection = try LegacyFileSelection.resolve([fixtures])
        let sourceURLs = [selection.importsURL, selection.recordsURL].compactMap { $0 }
        let sourceHashes = try sourceURLs.map { try digest($0) }
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = directory.appendingPathComponent("repository", isDirectory: true)
        let firstPrivate = directory.appendingPathComponent("first-private", isDirectory: true)
        let secondPrivate = directory.appendingPathComponent("second-private", isDirectory: true)
        try FileManager.default.createDirectory(at: repository, withIntermediateDirectories: true)
        let firstStore = PrivateWorkspaceStore(
            repositoryRoot: repository, privateDirectory: firstPrivate)

        _ = try WorkspaceTransferAction.migrateLegacy(selection: selection, into: firstStore)
        let secondImport = try WorkspaceTransferAction.migrateLegacy(
            selection: selection, into: firstStore)
        let imported = try firstStore.read()
        XCTAssertEqual(imported.originals.articles.count, 3)
        XCTAssertEqual(imported.originals.images.count, 18)
        XCTAssertTrue(secondImport.summary.contains("2 份输入已幂等跳过"))

        let backup = directory.appendingPathComponent("private-backup.json")
        _ = try WorkspaceTransferAction.exportBackup(from: firstStore, to: backup)
        let secondStore = PrivateWorkspaceStore(
            repositoryRoot: repository, privateDirectory: secondPrivate)
        let restore = try WorkspaceTransferAction.restoreBackup(from: backup, into: secondStore)
        XCTAssertEqual(try secondStore.read(), imported)
        XCTAssertEqual(restore.summary.contains("冲突 0 项"), true)
        XCTAssertEqual(restore.summary.contains("断链"), true)
        XCTAssertEqual(try sourceURLs.map { try digest($0) }, sourceHashes)
    }

    @MainActor
    func testBackupFilenameIsJSONAndStableForTheSameMoment() {
        let moment = Date(timeIntervalSince1970: 1_800_000_000)
        let first = WorkspaceTransferPanels.backupFilename(now: moment)
        let second = WorkspaceTransferPanels.backupFilename(now: moment)

        XCTAssertEqual(first, second)
        XCTAssertTrue(first.hasPrefix("MKTHOT-工作台全量备份-"))
        XCTAssertTrue(first.hasSuffix(".json"))
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkthot-transfer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func digest(_ url: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
    }
}
