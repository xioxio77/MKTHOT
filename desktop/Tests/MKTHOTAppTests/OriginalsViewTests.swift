import AppKit
import MKTHOTCore
import SwiftUI
import XCTest
@testable import MKTHOTApp

@MainActor
final class OriginalsViewTests: XCTestCase {
    func testPersonalOriginalsRendersAtMinimumWindowWithLongTitle() async throws {
        let fixture = try OriginalsFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let model = fixture.makeModel()
        let hosted = host(
            AnyView(PersonalOriginalsView().environmentObject(model)),
            size: NSSize(width: 640, height: 560)
        )
        defer { hosted.close() }

        try await settle(hosted.view)
        XCTAssertEqual(hosted.view.frame.size.width, 640, accuracy: 0.5)
        XCTAssertEqual(hosted.view.frame.size.height, 560, accuracy: 0.5)
        let image = try snapshot(hosted.view)
        XCTAssertEqual(CGFloat(image.pixelsWide) / image.size.width, hosted.window.backingScaleFactor, accuracy: 0.1)
        XCTAssertEqual(CGFloat(image.pixelsHigh) / image.size.height, hosted.window.backingScaleFactor, accuracy: 0.1)
        XCTAssertGreaterThan(sampledColorCount(image), 8)
        let topColors = sampledColorCount(image, rows: 0..<max(1, image.pixelsHigh / 10))
        let bottomColors = sampledColorCount(
            image, rows: max(0, image.pixelsHigh - image.pixelsHigh / 10)..<image.pixelsHigh)
        XCTAssertGreaterThan(max(topColors, bottomColors), 3, "固定头部和关闭操作应处于视口内")
    }

    func testDOCXAndCaptureUseNativeCanvasAtFitAndActualPixels() async throws {
        let fixture = try OriginalsFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let model = fixture.makeModel()
        let docxSource = OriginalImageSource.docx(
            fixture.originalImage,
            expectedArchivePath: fixture.originalFile.path
        )
        let docx = host(
            AnyView(
                OriginalImageViewer(title: fixture.longTitle, source: docxSource)
                    .environmentObject(model)
            ),
            size: NSSize(width: 600, height: 480)
        )
        defer { docx.close() }

        let docxCanvas = try await waitForCanvas(in: docx.view)
        try assertFitAndActualPixels(docxCanvas, in: docx.window)

        let capture = host(
            AnyView(
                OriginalImageViewer(
                    title: "现场截图", source: .capture(fixture.screenshot), showsDismissButton: false
                )
                .environmentObject(model)
            ),
            size: NSSize(width: 360, height: 420)
        )
        defer { capture.close() }
        let captureCanvas = try await waitForCanvas(in: capture.view)
        XCTAssertNotNil(captureCanvas.image)
        XCTAssertTrue(captureCanvas.bounds.insetBy(dx: -0.5, dy: -0.5).contains(captureCanvas.renderedImageRect))
        XCTAssertEqual(capture.view.frame.width, 360, accuracy: 0.5)
    }

    func testVideoTimecodeHandlesFractionsAndHugeFiniteValues() {
        XCTAssertEqual(OriginalVideoView.timecode(0), "00:00")
        XCTAssertEqual(OriginalVideoView.timecode(62.9), "01:02")
        XCTAssertEqual(OriginalVideoView.timecode(Double.greatestFiniteMagnitude), "99999:59+")
        XCTAssertEqual(OriginalVideoView.timecode(.infinity), "--:--")
        XCTAssertEqual(OriginalVideoView.timecode(-1), "--:--")
    }

    func testPersonalOriginalsCanAddEditAndRemoveCaptureAndVideo() throws {
        let fixture = try OriginalsFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let model = fixture.makeModel()

        var capture = OriginalCapture(
            id: "daily-capture", kind: .photo, path: fixture.screenshot.path, title: "现场照片")
        XCTAssertTrue(model.saveOriginalCapture(capture))
        XCTAssertEqual(model.workspace.originals.captures.first { $0.id == capture.id }?.title, "现场照片")
        capture.title = "重新命名"
        XCTAssertTrue(model.saveOriginalCapture(capture))
        XCTAssertEqual(model.workspace.originals.captures.first { $0.id == capture.id }?.title, "重新命名")

        var video = ExternalVideoReference(
            id: "daily-video", title: "参考视频", url: "https://example.invalid/reference",
            timepoints: [VideoTimepointNote(seconds: 84, note: "产品第一次出现")])
        XCTAssertTrue(model.saveOriginalVideo(video))
        video.timepoints.append(VideoTimepointNote(seconds: 120, note: "落版"))
        XCTAssertTrue(model.saveOriginalVideo(video))
        XCTAssertEqual(model.workspace.originals.videos.first { $0.id == video.id }?.timepoints.count, 2)

        XCTAssertTrue(model.removeOriginalCapture(id: capture.id))
        XCTAssertTrue(model.removeOriginalVideo(id: video.id))
        XCTAssertFalse(model.workspace.originals.captures.contains { $0.id == capture.id })
        XCTAssertFalse(model.workspace.originals.videos.contains { $0.id == video.id })
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.screenshot.path),
                      "移除照片索引不能删除本机原文件")
        XCTAssertFalse(model.saveOriginalCapture(OriginalCapture(
            id: "relative", kind: .screenshot, path: "relative/image.png")))
        XCTAssertNil(model.workspace.originals.captures.first { $0.id == "relative" })
        model.errorMessage = nil
    }

    func testStandaloneOriginalImageURLLoadsThroughNativeCanvas() async throws {
        let fixture = try OriginalsFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let model = fixture.makeModel()
        let image = OriginalImage(
            id: "standalone-image", url: URL(fileURLWithPath: fixture.screenshot.path).absoluteString,
            label: "独立截图")
        let hosted = host(
            AnyView(OriginalImageViewer(title: "独立截图", source: .standalone(image)).environmentObject(model)),
            size: NSSize(width: 520, height: 420)
        )
        defer { hosted.close() }
        let canvas = try await waitForCanvas(in: hosted.view)
        XCTAssertNotNil(canvas.image)
    }

    func testReplacingCapturePathReloadsImageWithoutChangingPagerID() async throws {
        let fixture = try OriginalsFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let model = fixture.makeModel()
        let hosted = host(AnyView(PersonalOriginalsView(initialSelection: .capture(fixture.screenshot.id))
            .environmentObject(model)), size: NSSize(width: 640, height: 560))
        defer { hosted.close() }
        let first = try await waitForCanvas(in: hosted.view)
        XCTAssertEqual(first.image?.representations.first?.pixelsWide, 64)
        var replacement = fixture.screenshot
        let url = fixture.root.appendingPathComponent("replacement.png")
        let bitmap = try snapshot(hosted.view)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
        replacement.path = url.path
        XCTAssertTrue(model.saveOriginalCapture(replacement))
        try await settle(hosted.view)
        let updated = try await waitForCanvas(in: hosted.view)
        XCTAssertEqual(updated.image?.representations.first?.pixelsWide, bitmap.pixelsWide)
        XCTAssertEqual(OriginalImageSource.capture(fixture.screenshot).id, OriginalImageSource.capture(replacement).id)
    }

    func testGlobalSearchCoversOriginalsTopicsMobileInboxAndCandidates() throws {
        let fixture = try OriginalsFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let model = fixture.makeModel()
        XCTAssertTrue(model.saveOriginalVideo(ExternalVideoReference(
            id: "search-video", title: "外链影片", url: "https://example.invalid/search",
            timepoints: [VideoTimepointNote(seconds: 12, note: "SEARCH_VIDEO_TIMEPOINT")]
        )))
        XCTAssertTrue(model.mutate {
            try model.store.upsertTopic(Topic(
                id: "search-topic", title: "搜索专题", question: "SEARCH_TOPIC_QUESTION",
                caseIds: ["case-a"],
                pairs: [.init(a: "case-a", b: "case-a", aAsset: "a.png", bAsset: "b.png", judgment: "SEARCH_PAIR")],
                brainstormMarkdown: "SEARCH_TOPIC_BRAINSTORM", updatedAt: WorkbenchTime.now()))
            try model.store.upsertObsidianCandidate(ObsidianCandidate(
                id: "search-candidate", title: "搜索候选", bodyMarkdown: "SEARCH_CANDIDATE_BODY",
                updatedAt: WorkbenchTime.now()))
        })
        let handoff = MobileHandoff(
            exportedAt: WorkbenchTime.now(), items: [MobileItem(
                itemId: "search-mobile", caseId: "case-a", kind: .note,
                note: "SEARCH_MOBILE_NOTE", updatedAt: WorkbenchTime.now(), withdrawn: false)])
        _ = try MobileHandoffImporter.importData(JSONEncoder().encode(handoff), into: model.store)
        model.load()

        XCTAssertEqual(model.search("第一段正文").map(\.kind), ["个人文章"])
        XCTAssertEqual(model.search("截图标题").map(\.kind), ["个人截图"])
        XCTAssertEqual(model.search("外链影片").map(\.kind), ["个人视频"])
        XCTAssertEqual(model.search("SEARCH_VIDEO_TIMEPOINT").map(\.kind), ["个人视频"])
        XCTAssertEqual(model.search("SEARCH_TOPIC_QUESTION").map(\.kind), ["专题"])
        XCTAssertEqual(model.search("SEARCH_PAIR").map(\.kind), ["专题"])
        XCTAssertEqual(model.search("SEARCH_TOPIC_BRAINSTORM").map(\.kind), ["专题"])
        XCTAssertEqual(model.search("SEARCH_MOBILE_NOTE").map(\.kind), ["手机收件"])
        XCTAssertEqual(model.search("SEARCH_CANDIDATE_BODY").map(\.kind), ["沉淀候选"])
    }

    private func assertFitAndActualPixels(_ canvas: ReaderAnnotationImageView, in window: NSWindow) throws {
        let scroll = try XCTUnwrap(canvas.enclosingScrollView as? ReaderZoomScrollView)
        scroll.layoutSubtreeIfNeeded()
        XCTAssertTrue(canvas.bounds.insetBy(dx: -0.5, dy: -0.5).contains(canvas.renderedImageRect))
        let viewport = scroll.contentView.frame.size
        XCTAssertEqual(canvas.frame.width, viewport.width, accuracy: 1)
        XCTAssertEqual(canvas.frame.height, viewport.height, accuracy: 1)

        scroll.apply(mode: .actualPixels)
        scroll.layoutSubtreeIfNeeded()
        let scale = max(window.backingScaleFactor, 1)
        XCTAssertEqual(canvas.frame.width, 64 / scale, accuracy: 1)
        XCTAssertEqual(canvas.frame.height, 32 / scale, accuracy: 1)

        scroll.apply(mode: .fit)
        scroll.layoutSubtreeIfNeeded()
        XCTAssertEqual(canvas.frame.width, scroll.contentView.frame.width, accuracy: 1)
        XCTAssertEqual(canvas.frame.height, scroll.contentView.frame.height, accuracy: 1)
    }

    private func waitForCanvas(in view: NSView) async throws -> ReaderAnnotationImageView {
        for _ in 0..<60 {
            view.layoutSubtreeIfNeeded()
            if let canvas = descendant(ReaderAnnotationImageView.self, in: view), canvas.image != nil {
                return canvas
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTFail("原件图片未在时限内载入原生画布")
        throw CocoaError(.fileReadUnknown)
    }

    private func host(_ rootView: AnyView, size: NSSize) -> HostedOriginalsView {
        let view = NSHostingView(rootView: rootView)
        view.sizingOptions = []
        view.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: 30, y: 30), size: size),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.setContentSize(size)
        view.layoutSubtreeIfNeeded()
        return HostedOriginalsView(view: view, window: window)
    }

    private func settle(_ view: NSView) async throws {
        for _ in 0..<4 {
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    private func descendant<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        view as? T ?? view.subviews.lazy.compactMap { self.descendant(type, in: $0) }.first
    }

    private func snapshot(_ view: NSView) throws -> NSBitmapImageRep {
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        return image
    }

    private func sampledColorCount(_ image: NSBitmapImageRep, rows: Range<Int>? = nil) -> Int {
        var colors = Set<UInt32>()
        let rows = rows ?? 0..<image.pixelsHigh
        for y in stride(from: rows.lowerBound, to: rows.upperBound, by: max(1, image.pixelsHigh / 50)) {
            for x in stride(from: 0, to: image.pixelsWide, by: max(1, image.pixelsWide / 50)) {
                guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let value = UInt32(color.redComponent * 255) << 16
                    | UInt32(color.greenComponent * 255) << 8
                    | UInt32(color.blueComponent * 255)
                colors.insert(value)
            }
        }
        return colors.count
    }
}

@MainActor
private struct HostedOriginalsView {
    let view: NSHostingView<AnyView>
    let window: NSWindow

    func close() {
        window.contentView = nil
        window.close()
    }
}

private struct OriginalsFixture {
    let root: URL
    let privateDirectory: URL
    let originalFile: OriginalFile
    let originalImage: OriginalImage
    let screenshot: OriginalCapture
    let longTitle = String(repeating: "超长个人原件标题", count: 18)

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkthot-originals-ui-\(UUID().uuidString)", isDirectory: true)
        privateDirectory = root.appendingPathComponent("private", isDirectory: true)
        let cases = root.appendingPathComponent("app/content/research-cases", isDirectory: true)
        try FileManager.default.createDirectory(at: cases, withIntermediateDirectories: true)
        let index = ResearchCaseIndex(edition: "ui-test", cases: [], leads: [])
        try JSONEncoder().encode(index).write(to: cases.appendingPathComponent("index.json"))

        let imageData = try Self.makePNG()
        let captureURL = root.appendingPathComponent("capture.png")
        try imageData.write(to: captureURL)
        screenshot = OriginalCapture(
            id: "screenshot", kind: .screenshot, path: captureURL.path,
            title: "截图标题"
        )
        let archive = root.appendingPathComponent("article.docx")
        try Self.makeDOCX(at: archive, imageData: imageData)
        originalFile = OriginalFile(id: "article", path: archive.path, bytes: 1, name: "article.docx")
        originalImage = OriginalImage(
            id: "article-image", archive: archive.path,
            member: "word/media/image1.png", label: "文中原图", bytes: imageData.count
        )

        let store = PrivateWorkspaceStore(repositoryRoot: root, privateDirectory: privateDirectory)
        let article = OriginalArticle(
            id: "article", title: longTitle, body: ["第一段正文。", "第二段正文。"],
            localFileId: originalFile.id, imageIds: [originalImage.id]
        )
        try store.editOriginals { originals in
            originals.articles = [article]
            originals.images = [originalImage]
            originals.files = [originalFile]
            originals.captures = [
                screenshot,
                OriginalCapture(id: "photo", kind: .photo, path: captureURL.path),
            ]
            originals.videos = [
                ExternalVideoReference(
                    id: "video", title: longTitle, url: "https://example.invalid/video",
                    timepoints: [
                        VideoTimepointNote(seconds: 62.9, note: "转场备注"),
                        VideoTimepointNote(seconds: Double.greatestFiniteMagnitude, note: "极大时间值"),
                    ]
                )
            ]
        }
    }

    @MainActor
    func makeModel() -> WorkbenchModel {
        WorkbenchModel(paths: WorkbenchPaths(environment: [
            "MKTHOT_REPOSITORY_ROOT": root.path,
            "MKTHOT_PRIVATE_DIR": privateDirectory.path,
        ]))
    }

    private static func makePNG() throws -> Data {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 32,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { throw CocoaError(.fileWriteUnknown) }
        guard let bytes = bitmap.bitmapData else { throw CocoaError(.fileWriteUnknown) }
        bytes.initialize(repeating: 0x74, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }

    private static func makeDOCX(at archive: URL, imageData: Data) throws {
        let root = archive.deletingLastPathComponent().appendingPathComponent("docx-source", isDirectory: true)
        let media = root.appendingPathComponent("word/media", isDirectory: true)
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        try imageData.write(to: media.appendingPathComponent("image1.png"))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = root
        process.arguments = ["-q", archive.path, "word/media/image1.png"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
}
