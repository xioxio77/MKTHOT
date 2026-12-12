import Foundation
import XCTest

@testable import MKTHOTCore

final class CaseAndLegacyTests: XCTestCase {
    func testLoadsCanonicalFourCasesWithoutV2Optionals() throws {
        let directory: URL
        if let injected = ProcessInfo.processInfo.environment["MKTHOT_TEST_CASES_DIR"] {
            directory = URL(fileURLWithPath: injected, isDirectory: true)
        } else {
            let desktop = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            directory = desktop.deletingLastPathComponent()
                .appendingPathComponent("app/content/research-cases", isDirectory: true)
        }
        let repository = CaseRepository(directoryURL: directory)

        let index = try repository.loadIndex()
        let cases = try repository.loadCases()
        XCTAssertEqual(cases.count, index.cases.count)
        XCTAssertEqual(Set(cases.map(\.id)), Set(index.cases.map(\.id)))
        let knownIDs: Set<String> = [
            "insight-1f976fc53fa8", "insight-b6711ee9b949", "insight-01342f1ebb35",
            "insight-didi-12yr-service-2026",
        ]
        XCTAssertTrue(knownIDs.isSubset(of: Set(cases.map(\.id))))
        XCTAssertTrue(cases.allSatisfy { !$0.channels.isEmpty })
    }

    func testLoadsFutureFiveCaseIndexWithCompleteV2Case() throws {
        let directory = try temporaryDirectory()
        var entries: [ResearchCaseIndexEntry] = []
        for number in 1...5 {
            let id = "case-\(number)"
            let file = "\(id).json"
            entries.append(ResearchCaseIndexEntry(id: id, file: file))
            var value = researchCase(id: id, completeV2: number == 5)
            if number == 5 { value.contentHash = try value.calculatedContentHash() }
            try AtomicJSONStore.encoder().encode(value).write(to: directory.appendingPathComponent(file))
        }
        let index = ResearchCaseIndex(edition: "v2", cases: entries, leads: [])
        try AtomicJSONStore.encoder().encode(index).write(to: directory.appendingPathComponent("index.json"))

        let loaded = try CaseRepository(directoryURL: directory).loadCases()
        XCTAssertEqual(loaded.count, 5)
        XCTAssertTrue(loaded.prefix(4).allSatisfy { $0.webEdition == nil })
        XCTAssertEqual(loaded.last?.revision, "r2")
        XCTAssertEqual(loaded.last?.webEdition?.representativeAsset, "figure-1")
        XCTAssertEqual(loaded.last?.contentHash, try loaded.last?.calculatedContentHash())
    }

    func testAnchorRevisionPrefersAuthoredValuesAndHashesLegacyContent() throws {
        let legacy = researchCase(id: "legacy", completeV2: false)
        let digest = try legacy.anchorRevision()
        XCTAssertTrue(digest.hasPrefix("sha256:"))
        XCTAssertEqual(digest.count, 71)
        XCTAssertEqual(digest, try legacy.anchorRevision())
        XCTAssertEqual(String(digest.dropFirst("sha256:".count)), try legacy.calculatedContentHash())

        var changed = legacy
        changed.dek = "Changed summary"
        XCTAssertNotEqual(digest, try changed.anchorRevision())

        changed.contentHash = "content-hash"
        XCTAssertEqual(try changed.anchorRevision(), "content-hash")
        changed.revision = "r9"
        XCTAssertEqual(try changed.anchorRevision(), "r9")
    }

    func testRejectsTraversalInIndex() throws {
        let remote = CaseRepository(directoryURL: URL(string: "https://example.invalid/cases/")!)
        XCTAssertThrowsError(try remote.loadIndex()) { error in
            XCTAssertEqual(error as? CaseRepositoryError, .directoryMustBeFileURL)
        }
        let directory = try temporaryDirectory()
        let index = ResearchCaseIndex(
            edition: "v2",
            cases: [ResearchCaseIndexEntry(id: "x", file: "../x.json")],
            leads: []
        )
        try JSONEncoder().encode(index).write(to: directory.appendingPathComponent("index.json"))
        XCTAssertThrowsError(try CaseRepository(directoryURL: directory).loadCases()) { error in
            XCTAssertEqual(error as? CaseRepositoryError, .unsafeFileName("../x.json"))
        }
    }

    func testRejectsCaseSymlinkThatEscapesCanonicalDirectory() throws {
        let directory = try temporaryDirectory()
        let outside = try temporaryDirectory().appendingPathComponent("outside.json")
        try JSONEncoder().encode(researchCase(id: "outside", completeV2: false)).write(to: outside)
        try FileManager.default.createSymbolicLink(
            at: directory.appendingPathComponent("linked.json"),
            withDestinationURL: outside
        )
        let index = ResearchCaseIndex(
            edition: "v2",
            cases: [ResearchCaseIndexEntry(id: "outside", file: "linked.json")],
            leads: []
        )
        try JSONEncoder().encode(index).write(to: directory.appendingPathComponent("index.json"))

        XCTAssertThrowsError(try CaseRepository(directoryURL: directory).loadCases()) { error in
            XCTAssertEqual(error as? CaseRepositoryError, .unsafeFileName("linked.json"))
        }
    }

    func testLegacyImportsAndNonemptyRecordsArePreservedAndIdempotent() throws {
        let root = try temporaryDirectory()
        let importsURL = root.appendingPathComponent("synthetic-imports.json")
        let recordsURL = root.appendingPathComponent("synthetic-records.json")
        try fixtureImports().write(to: importsURL)
        try fixtureRecords().write(to: recordsURL)
        let importsBytesBefore = try Data(contentsOf: importsURL)
        let recordsBytesBefore = try Data(contentsOf: recordsURL)
        let store = PrivateWorkspaceStore(repositoryRoot: root)
        let importer = LegacyImporter()

        let first = try importer.importFiles(importsURL: importsURL, recordsURL: recordsURL, into: store)
        XCTAssertEqual(first.count, 2)
        XCTAssertFalse(first.contains(where: \.alreadyImported))
        var workspace = try store.read()
        XCTAssertEqual(workspace.originals.articles.count, 1)
        XCTAssertEqual(workspace.originals.images.count, 2)
        XCTAssertEqual(workspace.originals.files.count, 1)
        XCTAssertEqual(workspace.originals.articles[0].editorialStatus, "kept")
        XCTAssertEqual(workspace.originals.images.map(\.archive), ["bundle.zip", "bundle.zip"])
        XCTAssertEqual(workspace.originals.images.map(\.member), ["image-1.png", "image-2.png"])
        XCTAssertEqual(workspace.originals.images.map(\.label), ["Figure one", "Figure two"])
        XCTAssertEqual(workspace.originals.articles[0].imageIds, ["zip-image-1", "zip-image-2"])
        XCTAssertEqual(workspace.originals.articles[0].localFileId, "article-a")
        XCTAssertEqual(workspace.originals.files[0].name, "article.docx")
        XCTAssertEqual(workspace.readIds, ["case-a", "case-b"])
        XCTAssertEqual(workspace.legacyRecords.first(where: { $0.id == "notes" })?.items.count, 2)
        XCTAssertEqual(workspace.figureNotes.map(\.id), ["note-v2"])
        XCTAssertEqual(workspace.topics.map(\.id), ["topic-v2"])
        XCTAssertEqual(workspace.obsidianCandidates.map(\.id), ["candidate-v2"])
        XCTAssertEqual(first.last?.mappedRecordCount, 3)
        XCTAssertEqual(
            workspace.legacyRecords.first(where: { $0.id == "opaqueIds" })?.items,
            [.integer(9_007_199_254_740_993_123)]
        )
        XCTAssertEqual(workspace.legacyRecords.first(where: { $0.id == "revision" })?.sourceWasArray, false)
        XCTAssertEqual(
            workspace.legacyRecords.first(where: { $0.id == "singleItemArray" })?.sourceWasArray, true)
        XCTAssertEqual(try Data(contentsOf: importsURL), importsBytesBefore)
        XCTAssertEqual(try Data(contentsOf: recordsURL), recordsBytesBefore)

        let second = try importer.importFiles(importsURL: importsURL, recordsURL: recordsURL, into: store)
        XCTAssertTrue(second.allSatisfy(\.alreadyImported))
        workspace = try store.read()
        XCTAssertEqual(workspace.originals.articles.count, 1)
        XCTAssertEqual(workspace.legacyRecords.filter { $0.id == "notes" }.count, 1)
    }

    func testRecordsFileWithOnlyReadIdsIsAccepted() throws {
        let root = try temporaryDirectory()
        let recordsURL = root.appendingPathComponent("records.json")
        try Data(#"{"readIds":[]}"#.utf8).write(to: recordsURL)
        let store = PrivateWorkspaceStore(repositoryRoot: root)

        let reports = try LegacyImporter().importFiles(recordsURL: recordsURL, into: store)
        XCTAssertEqual(reports.first?.importedReadIdCount, 0)
        XCTAssertEqual(try store.read().legacyRecords, [LegacyRecordGroup(id: "readIds", items: [])])
    }

    func testReformattedLegacyInputRetainsEnrichedFileAndImageIdentities() throws {
        let root = try temporaryDirectory()
        let url = root.appendingPathComponent("migration.json")
        let input = fixtureImports()
        let store = PrivateWorkspaceStore(repositoryRoot: root)
        try input.write(to: url)
        _ = try LegacyImporter().importFiles(importsURL: url, into: store)
        let originals = try store.read().originals
        try (input + Data([0x0a])).write(to: url)
        _ = try LegacyImporter().importFiles(importsURL: url, into: store)
        XCTAssertEqual(try store.read().originals, originals)
    }

    func testMalformedSecondInputRollsBackBothFiles() throws {
        let root = try temporaryDirectory()
        let importsURL = root.appendingPathComponent("imports.json")
        let recordsURL = root.appendingPathComponent("records.json")
        try fixtureImports().write(to: importsURL)
        try Data(#"{"readIds":[7]}"#.utf8).write(to: recordsURL)
        let store = PrivateWorkspaceStore(repositoryRoot: root)

        XCTAssertThrowsError(
            try LegacyImporter().importFiles(importsURL: importsURL, recordsURL: recordsURL, into: store))
        let workspace = try store.read()
        XCTAssertTrue(workspace.originals.articles.isEmpty)
        XCTAssertTrue(workspace.legacyImports.isEmpty)
    }

    func testDanglingLegacyImageRollsBackImport() throws {
        let root = try temporaryDirectory()
        let importsURL = root.appendingPathComponent("imports.json")
        let broken = String(decoding: fixtureImports(), as: UTF8.self)
            .replacingOccurrences(of: "/legacy/image/zip-image-1", with: "/legacy/image/missing-image")
        try Data(broken.utf8).write(to: importsURL)
        let store = PrivateWorkspaceStore(repositoryRoot: root)

        XCTAssertThrowsError(try LegacyImporter().importFiles(importsURL: importsURL, into: store)) { error in
            XCTAssertEqual(
                error as? LegacyImporterError,
                .missingImageReference(articleID: "article-a", imageID: "missing-image"))
        }
        XCTAssertTrue(try store.read().originals.articles.isEmpty)
    }

    func testMismatchedLegacyImageSizeRollsBackImport() throws {
        let root = try temporaryDirectory()
        let importsURL = root.appendingPathComponent("imports.json")
        let broken = String(decoding: fixtureImports(), as: UTF8.self)
            .replacingOccurrences(
                of: "\"url\":\"/legacy/image/zip-image-2\",\"size\":110",
                with: "\"url\":\"/legacy/image/zip-image-2\",\"size\":111"
            )
        try Data(broken.utf8).write(to: importsURL)
        let store = PrivateWorkspaceStore(repositoryRoot: root)

        XCTAssertThrowsError(try LegacyImporter().importFiles(importsURL: importsURL, into: store)) { error in
            XCTAssertEqual(
                error as? LegacyImporterError,
                .mismatchedImageReference(articleID: "article-a", imageID: "zip-image-2"))
        }
        XCTAssertTrue(try store.read().originals.images.isEmpty)
    }

    private func researchCase(id: String, completeV2: Bool) -> ResearchCase {
        ResearchCase(
            id: id,
            title: "Synthetic case",
            dek: "Synthetic summary",
            question: "What changed?",
            sections: [ResearchSection(title: "Section", paragraphs: ["Body"], sourceIds: ["s1"])],
            sources: [
                ResearchSource(
                    id: "s1", title: "Source", publisher: "Publisher", url: "https://example.invalid/source",
                    note: "Synthetic")
            ],
            channels: [ResearchChannel(channel: "print", finding: "Finding", sourceIds: ["s1"])],
            openQuestions: ["What next?"],
            visualReferences: [
                VisualReference(
                    label: "Figure", observation: "Observation", url: "https://example.invalid/image",
                    sourcePageUrl: "https://example.invalid/source", asset: "figure-1", sha256: "synthetic",
                    displayRights: "reference", observedAt: "2026-12-03T00:00:00Z")
            ],
            revision: completeV2 ? "r2" : nil,
            contentHash: nil,
            valueType: completeV2 ? "creative" : nil,
            themes: completeV2 ? ["theme"] : nil,
            webEdition: completeV2 ? WebEdition(representativeAsset: "figure-1", body: "Web edition") : nil,
            evidenceBoundary: completeV2 ? "Synthetic boundary" : nil
        )
    }

    private func fixtureImports() -> Data {
        Data(
            #"""
            {
              "schema":"legacy-1","python":"runtime","note":"synthetic",
              "articles":[{
                "id":"article-a","revision":"r1","contentHash":"hash-a","title":"Synthetic article",
                "publishedAt":"2026-01-01","dateKind":"published","valueType":"creative","themes":["theme"],
                "learning":{"question":"Why?","mechanisms":["contrast"]},"body":["Paragraph"],
                "whyWorth":"Reason","value":"Value","boundary":"Boundary","sources":[],"visualReferences":[],
                "localImages":[
                  {"label":"Figure one","url":"/legacy/image/zip-image-1","size":100},
                  {"label":"Figure two","url":"/legacy/image/zip-image-2","size":110}
                ],
                "localFile":{"name":"article.docx","path":"bundle.zip","bytes":200,"sha256":"file-hash"},
                "editorialStatus":"kept","editorialReason":"Synthetic","catalogStatus":"active"
              }],
              "images":[
                {"id":"zip-image-1","archive":"bundle.zip","member":"image-1.png","size":100},
                {"id":"zip-image-2","archive":"bundle.zip","member":"image-2.png","size":110}
              ],
              "files":[{"id":"article-a","path":"bundle.zip","sha256":"file-hash","bytes":200}]
            }
            """#.utf8)
    }

    private func fixtureRecords() -> Data {
        Data(
            #"""
            {
              "revision":3,
              "readIds":["case-a","case-b"],
              "notes":[
                {"id":"note-v2","caseId":"case-a","caseRevision":"r1","asset":"figure-a","text":"Mapped note","editHistory":[],"withdrawn":false,"updatedAt":"2026-12-03T00:00:00Z"},
                {"id":"legacy-note","text":"Archived only"}
              ],
              "topics":[{"id":"topic-v2","title":"Synthetic topic","question":"Compare?","caseIds":["case-a","case-b"],"pairs":[{"a":"case-a","b":"case-b","judgment":"Different"}],"brainstormMarkdown":"Draft","updatedAt":"2026-12-03T00:00:00Z"}],
              "candidates":[{"id":"candidate-v2","title":"Candidate","bodyMarkdown":"Body","caseIds":["case-a"],"updatedAt":"2026-12-03T00:00:00Z"}],
              "opaqueIds":[9007199254740993123],
              "singleItemArray":[3]
            }
            """#.utf8)
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
}
