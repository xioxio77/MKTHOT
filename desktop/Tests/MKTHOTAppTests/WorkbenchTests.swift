import Foundation
import MKTHOTCore
import XCTest
@testable import MKTHOTApp

final class WorkbenchTests: XCTestCase {
    @MainActor
    func testStationCommandsUseOneTwoThreeAndRetainTheReaderSelection() throws {
        let model = WorkbenchModel(paths: try isolatedPaths())
        XCTAssertEqual(Station.allCases.map { $0.shortcut.character }, ["1", "2", "3"])
        model.selectCase("case", asset: "second.png")
        for station in [Station.topics, .desk, .reader] {
            model.navigate(station)
            XCTAssertEqual(model.station, station)
        }
        XCTAssertEqual(model.selectedAsset, "second.png")
    }

    @MainActor
    func testReadAnnotateSearchAndResumeFromPrivateDirectory() throws {
        let paths = try isolatedPaths()
        let model = WorkbenchModel(paths: paths)
        XCTAssertNil(model.loadError)
        model.selectCase("case", asset: "second.png")
        model.rememberSection(0, in: try XCTUnwrap(model.selectedCase))
        let note = FigureNote(id: "pin", caseId: "case", caseRevision: "r1", asset: "second.png",
                              pin: .init(x: 0.2, y: 0.7), text: "旁批的锚点", updatedAt: WorkbenchTime.now())
        XCTAssertTrue(model.saveNote(note))
        var edit = note
        edit.text = "编辑后的锚点"
        XCTAssertTrue(model.saveNote(edit))
        var idea = Brainstorm(id: "idea", title: "留白", bodyMarkdown: "尝试改变文字的位置",
                              caseIds: ["case"], assets: ["second.png"], updatedAt: WorkbenchTime.now())
        XCTAssertTrue(model.saveBrainstorm(idea))
        idea.bodyMarkdown = "更换文字位置"
        XCTAssertTrue(model.saveBrainstorm(idea))
        XCTAssertEqual(model.search("原作").first?.kind, "案例")
        XCTAssertEqual(model.search("背面图注").first?.kind, "图注")
        XCTAssertEqual(model.search("锚点").first?.kind, "旁批")
        XCTAssertEqual(model.search("更换").first?.kind, "脑暴")
        XCTAssertEqual(model.workspace.figureNotes.first?.editHistory.first?.text, note.text)
        XCTAssertEqual(model.workspace.brainstorms.first?.editHistory.first?.bodyMarkdown, "尝试改变文字的位置")
        XCTAssertTrue(model.setWithdrawn(true, noteID: "pin"))
        XCTAssertTrue(model.search("锚点").isEmpty)
        XCTAssertTrue(model.setWithdrawn(false, noteID: "pin"))

        let reopened = WorkbenchModel(paths: paths)
        reopened.resume()
        XCTAssertEqual(reopened.selectedAsset, "second.png")
        XCTAssertEqual(reopened.workspace.lastSession?.sectionIndex, 0)
        XCTAssertEqual(reopened.workspace.readIds, ["case"])
        XCTAssertEqual(reopened.workspace.figureNotes.first?.pin, note.pin)
        XCTAssertEqual(reopened.workspace.brainstorms.first?.bodyMarkdown, idea.bodyMarkdown)
        XCTAssertEqual(reopened.store.workspaceURL.deletingLastPathComponent(), paths.privateDirectory)
        try AtomicJSONStore.validatePrivatePermissions(at: reopened.store.workspaceURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.repository.appendingPathComponent("app/var").path))
    }

    @MainActor
    func testHandoffDigestSurvivesRelaunchAndNewVersionsReturn() throws {
        let paths = try isolatedPaths()
        let model = WorkbenchModel(paths: paths)
        let file = paths.repository.appendingPathComponent("mobile.json")
        var item = MobileItem(itemId: "entry", caseId: "case", kind: .note, note: "看看第二幅",
                              updatedAt: "2026-01-01T00:00:00Z", withdrawn: false)
        func writePackage() throws {
            try JSONEncoder().encode(MobileHandoff(exportedAt: item.updatedAt, items: [item])).write(to: file)
        }
        try writePackage()
        model.importMobileFile(file)
        XCTAssertEqual(model.pendingItems.map(\.itemId), ["entry"])
        model.digest(itemID: item.itemId)
        let reopened = WorkbenchModel(paths: paths)
        reopened.importMobileFile(file)
        XCTAssertTrue(reopened.pendingItems.isEmpty)
        item.note = "补充一处"
        item.updatedAt = "2026-02-01T00:00:00Z"
        try writePackage()
        reopened.importMobileFile(file)
        XCTAssertEqual(reopened.pendingItems.first?.note, item.note)
        XCTAssertNil(reopened.errorMessage)
    }

    @MainActor
    func testMobileInboxItemOpensItsNumberedFigureAndFallsBackSafely() throws {
        let model = WorkbenchModel(paths: try isolatedPaths())
        let numbered = CollectedItem(
            itemId: "numbered", caseId: "case", asset: nil, figureNumber: 2,
            kind: .both, updatedAt: "2026-01-01T00:00:00Z", withdrawn: false)
        XCTAssertFalse(model.openCollectedItem(numbered, confirmMapping: { warning in
            XCTAssertTrue(warning.contains("请先核对画面，再确认继续"))
            return false
        }))
        XCTAssertEqual(model.station, .desk)
        XCTAssertTrue(model.errorMessage?.contains("尚未绑定这条手机记录") == true)
        model.errorMessage = nil
        XCTAssertTrue(model.openCollectedItem(numbered, confirmMapping: { _ in true }))
        XCTAssertEqual(model.station, .reader)
        XCTAssertEqual(model.selectedCaseID, "case")
        XCTAssertEqual(model.selectedAsset, "second.png")
        XCTAssertEqual(model.workspace.lastSession?.figureNumber, 2)
        XCTAssertTrue(model.importMessage?.contains("未携带案例版本与稳定图片标识") == true)
        XCTAssertTrue(model.importMessage?.contains("已由你确认本次映射") == true)

        let legacy = CollectedItem(
            itemId: "legacy", caseId: "case", asset: "second.png",
            kind: .note, updatedAt: "2026-01-01T00:00:01Z", withdrawn: false)
        XCTAssertTrue(model.openCollectedItem(legacy, confirmMapping: { warning in
            XCTAssertTrue(warning.contains("背面图注"))
            return true
        }))
        var unknownAsset = legacy
        unknownAsset.asset = "missing.png"
        XCTAssertFalse(model.openCollectedItem(unknownAsset))
        model.errorMessage = nil
        XCTAssertEqual(model.selectedAsset, "second.png")

        let outOfRange = CollectedItem(
            itemId: "future", caseId: "case", asset: nil, figureNumber: 99,
            kind: .deepDive, updatedAt: "2026-01-01T00:00:02Z", withdrawn: false)
        model.navigate(.desk)
        model.openCollectedItem(outOfRange)
        XCTAssertEqual(model.station, .desk)
        XCTAssertEqual(model.selectedAsset, "second.png")
        XCTAssertTrue(model.errorMessage?.contains("当前只有 2 张原作") == true)

        model.errorMessage = nil
        var minimum = outOfRange
        minimum.figureNumber = .min
        model.openCollectedItem(minimum)
        XCTAssertEqual(model.station, .desk)
        XCTAssertTrue(model.errorMessage?.contains("当前只有 2 张原作") == true)

        model.errorMessage = nil
        let missingCase = CollectedItem(
            itemId: "missing", caseId: "gone", figureNumber: 1,
            kind: .note, updatedAt: "2026-01-01T00:00:03Z", withdrawn: false)
        model.openCollectedItem(missingCase)
        XCTAssertEqual(model.station, .desk)
        XCTAssertTrue(model.errorMessage?.contains("已不在当前选本") == true)
    }

    @MainActor
    func testDeferredLoadRetriesAfterMissingIndexWithoutReadingDuringInit() async throws {
        let paths = try isolatedPaths()
        let index = paths.repository.appendingPathComponent("app/content/research-cases/index.json")
        let data = try Data(contentsOf: index)
        try FileManager.default.removeItem(at: index)
        let model = WorkbenchModel(paths: paths, autoLoad: false)
        XCTAssertNil(model.loadError)
        XCTAssertFalse(model.catalogReady)
        XCTAssertFalse(FileManager.default.fileExists(atPath: model.store.workspaceURL.path))
        await model.loadCatalogAfterLaunch()
        XCTAssertNotNil(model.loadError)
        try data.write(to: index)
        await model.loadCatalogAfterLaunch()
        XCTAssertTrue(model.catalogReady)
        XCTAssertNil(model.loadError)
        XCTAssertEqual(model.cases.map(\.id), ["case"])
    }

    func testAssetPathsResolveLocalMaterialAndRejectEscapingLinks() throws {
        let paths = try isolatedPaths()
        let dir = paths.repository.appendingPathComponent("app/content/research-cases")
        let materials = dir.appendingPathComponent("materials", isDirectory: true)
        let image = materials.appendingPathComponent("second.png")
        // A legacy copy with the same name must never shadow the current original.
        try Data().write(to: dir.appendingPathComponent("second.png"))
        XCTAssertEqual(paths.imageURL(asset: "second.png")?.path, image.resolvingSymlinksInPath().path)
        XCTAssertEqual(paths.imageURL(asset: "/__local/materials/second.png")?.path, image.resolvingSymlinksInPath().path)
        XCTAssertNil(paths.imageURL(asset: "/__local/materials/../second.png"))
        let outside = paths.repository.appendingPathComponent("outside.png")
        try Data().write(to: outside)
        try FileManager.default.createSymbolicLink(at: materials.appendingPathComponent("out.png"), withDestinationURL: outside)
        XCTAssertNil(paths.imageURL(asset: "out.png"))
        XCTAssertNil(paths.imageURL(asset: "../../../outside.png"))
        XCTAssertNil(paths.imageURL(asset: outside.path))
    }

    @MainActor
    func testLaunchEditionResolvesItsFourteenOriginals() throws {
        let privateDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: privateDirectory) }
        let paths = WorkbenchPaths(environment: ["MKTHOT_PRIVATE_DIR": privateDirectory.path])
        let model = WorkbenchModel(paths: paths)
        XCTAssertNil(model.loadError)
        let expected = [
            "insight-1f976fc53fa8": 2, "insight-b6711ee9b949": 2, "insight-01342f1ebb35": 2,
            "insight-didi-12yr-service-2026": 4, "cn-2026-mcdonalds-workbuddy-1024": 4,
        ]
        let materials = paths.repository.appendingPathComponent("app/content/research-cases/materials")
        // Git intentionally omits the twelve local-study files. Skip only on a checkout
        // without any of those originals, never on a partial installation or a resolver failure.
        let privateRefs = model.cases.flatMap(\.visualReferences).filter { $0.displayRights == "local-study" }
        try XCTSkipIf(!privateRefs.isEmpty && privateRefs.allSatisfy {
            !FileManager.default.fileExists(atPath: materials.appendingPathComponent($0.asset).path)
        }, "此签出没有本机研读原图，十四图整体验收须在有原件的本机运行。")
        for (id, count) in expected {
            let item = try XCTUnwrap(model.cases.first { $0.id == id })
            XCTAssertEqual(item.visualReferences.count, count, id)
            model.selectCase(id)
            for ref in item.visualReferences {
                XCTAssertEqual(model.imageURL(asset: ref.asset)?.path,
                               materials.appendingPathComponent(ref.asset).resolvingSymlinksInPath().path, ref.asset)
            }
            XCTAssertNil(model.errorMessage)
        }
    }

    private func isolatedPaths() throws -> WorkbenchPaths {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = root.appendingPathComponent("repository", isDirectory: true)
        let directory = repository.appendingPathComponent("app/content/research-cases", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let index = ResearchCaseIndex(edition: "test", cases: [.init(id: "case", file: "case.json")], leads: [])
        let refs = ["first.png", "second.png"].enumerated().map { offset, asset in
            VisualReference(label: offset == 0 ? "正面" : "背面图注", observation: "边缘",
                            url: "", sourcePageUrl: "", asset: asset, sha256: "", displayRights: "", observedAt: "")
        }
        let item = ResearchCase(id: "case", title: "一本原作", dek: "练习", question: "怎样看图？",
                                sections: [.init(title: "构图", paragraphs: ["观察图像的比例。"], sourceIds: [])],
                                sources: [], channels: [], openQuestions: [], visualReferences: refs, revision: "r1")
        try JSONEncoder().encode(index).write(to: directory.appendingPathComponent("index.json"))
        try JSONEncoder().encode(item).write(to: directory.appendingPathComponent("case.json"))
        let materials = directory.appendingPathComponent("materials", isDirectory: true)
        try FileManager.default.createDirectory(at: materials, withIntermediateDirectories: true)
        try Data().write(to: materials.appendingPathComponent("second.png"))
        return WorkbenchPaths(environment: ["MKTHOT_REPOSITORY_ROOT": repository.path,
                                             "MKTHOT_PRIVATE_DIR": root.appendingPathComponent("private").path])
    }
}
