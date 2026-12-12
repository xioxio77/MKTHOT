import AppKit
import SwiftUI
import XCTest
import MKTHOTCore
@testable import MKTHOTApp

@MainActor
final class LayoutTests: XCTestCase {
    func testLaunchEditionShowsRealOriginalsAndFullWidthWorkBuddyInNarrowReader() async throws {
        let privateDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: privateDirectory) }
        let domain = "local.mkthot.real-layout-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let model = WorkbenchModel(paths: WorkbenchPaths(environment: ["MKTHOT_PRIVATE_DIR": privateDirectory.path]),
                                   defaults: defaults)
        XCTAssertNil(model.loadError)
        let hosting = NSHostingView(rootView: WorkbenchWindow(rememberWindow: false).environmentObject(model))
        hosting.sizingOptions = []
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        defer { window.contentView = nil; window.close() }
        window.setFrame(NSRect(x: 40, y: 40, width: 640, height: 560), display: false)
        func settle() async throws {
            hosting.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(60))
            hosting.layoutSubtreeIfNeeded()
        }
        try await settle()
        if let output = qaOutputDirectory {
            try writePNG(snapshot(hosting), named: "desk-real-narrow.png", to: output)
        }
        let materials = model.paths.repository.appendingPathComponent("app/content/research-cases/materials")
        for item in model.cases where !item.visualReferences.isEmpty {
            model.selectCase(item.id)
            for ref in item.visualReferences {
                let original = materials.appendingPathComponent(ref.asset)
                // Private files are intentionally absent from a Git-only checkout.
                if ref.displayRights == "local-study", !FileManager.default.fileExists(atPath: original.path) { continue }
                model.selectAsset(ref.asset)
                try await settle()
                let canvas = try XCTUnwrap(descendant(ReaderAnnotationImageView.self, in: hosting), ref.asset)
                XCTAssertEqual(canvas.imagePath, original.resolvingSymlinksInPath().path)
                XCTAssertNotNil(canvas.image, ref.asset)
                XCTAssertGreaterThan(canvas.renderedImageRect.width, 0)
                XCTAssertGreaterThan(canvas.renderedImageRect.height, 0)
                XCTAssertTrue(canvas.bounds.insetBy(dx: -0.5, dy: -0.5).contains(canvas.renderedImageRect))
            }
        }
        model.selectCase("cn-2026-mcdonalds-workbuddy-1024")
        try await settle()
        XCTAssertEqual(model.selectedCase?.visualReferences.count, 4)
        XCTAssertNil(model.errorMessage)
        if let output = qaOutputDirectory {
            try writePNG(snapshot(hosting), named: "workbuddy-narrow.png", to: output)
            // Exercise the same navigation used by search and section references before capturing
            // the two reading states. Only public text and this synthetic highlight enter the capture.
            let item = try XCTUnwrap(model.selectedCase)
            let section = try XCTUnwrap(item.sections.firstIndex { $0.paragraphs.contains { $0.hasPrefix("|") } })
            let quote = try XCTUnwrap(item.sections[section].paragraphs.first { $0.hasPrefix("|") })
            let mark = TextHighlight(id: "layout-table", caseId: item.id, caseRevision: try item.anchorRevision(),
                sectionIndex: section, quote: quote, occurrence: 0, comment: "", updatedAt: WorkbenchTime.now())
            XCTAssertTrue(model.saveHighlight(mark))
            model.readerTab = .notes
            try await settle()
            XCTAssertTrue(model.openTextHighlight(mark))
            try await settle()
            let tableScroll = try XCTUnwrap(articleScrollView(in: hosting))
            XCTAssertGreaterThan(tableScroll.documentVisibleRect.minY, 0, "截图应已滚到对比表")
            try writePNG(snapshot(hosting), named: "table-narrow.png", to: output)
            let id = try XCTUnwrap(item.sections.last?.sourceIds.last)
            XCTAssertTrue(model.openSource(id, in: item))
            try await settle()
            try await Task.sleep(for: .milliseconds(500))
            try writePNG(snapshot(hosting), named: "source-narrow.png", to: output)

            // Capture the same A/B layout with locally available launch artwork for visual QA.
            let illustrated = model.cases.compactMap { item -> (id: String, asset: String)? in
                item.visualReferences.first { model.imageURL(asset: $0.asset) != nil }.map { (item.id, $0.asset) }
            }
            if illustrated.count >= 2 {
                let a = illustrated[0], b = illustrated[1]
                let topic = Topic(id: "layout-real-pair", title: "两件原作的视觉重心", question: "视线先落在哪里？",
                                  caseIds: [a.id, b.id],
                                  pairs: [TopicPair(a: a.id, b: b.id, aAsset: a.asset, bAsset: b.asset, judgment: "")],
                                  brainstormMarkdown: "", updatedAt: WorkbenchTime.now())
                XCTAssertTrue(model.saveTopic(topic))
                model.openTopic(topic.id)
                model.typeStep = 4
                try await settle()
                try writePNG(snapshot(hosting), named: "topic-artwork-narrow.png", to: output)
                window.setFrame(NSRect(x: 40, y: 40, width: 1220, height: 800), display: false)
                model.isDark = true
                model.typeStep = 0
                try await settle()
                try writePNG(snapshot(hosting), named: "topic-artwork-dark-wide.png", to: output)
                // Mount the darkroom in the same offscreen window without changing macOS Spaces.
                model.inDarkroom = true
                model.selectCase(a.id, asset: a.asset)
                try await settle()
                try writePNG(snapshot(hosting), named: "reader-artwork-darkroom.png", to: output)
            }
        }
    }

    private func descendant<T: NSView>(_ type: T.Type, in parent: NSView) -> T? {
        parent as? T ?? parent.subviews.lazy.compactMap { self.descendant(type, in: $0) }.first
    }

    private func articleScrollView(in view: NSView) -> NSScrollView? {
        // Exclude the horizontal navigation strip and the table's nested horizontal scroller.
        if let scroll = view as? NSScrollView, let document = scroll.documentView,
           document.bounds.height > scroll.contentSize.height + 100 { return scroll }
        return view.subviews.lazy.compactMap { self.articleScrollView(in: $0) }.first
    }

    func testTopicShowsTwoIndependentCanvasesAndVisibleSaveButton() throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let domain = "local.mkthot.topic-layout-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let model = WorkbenchModel(paths: WorkbenchPaths(environment: [
            "MKTHOT_REPOSITORY_ROOT": fixture.root.path, "MKTHOT_PRIVATE_DIR": fixture.privateDirectory.path,
        ]), defaults: defaults)
        let topic = Topic(id: "layout-topic", title: "比较两处入口", question: "先看到什么？",
            caseIds: [Fixture.caseID, "layout-case-2"],
            pairs: [TopicPair(a: Fixture.caseID, b: "layout-case-2", aAsset: Fixture.asset,
                              bAsset: Fixture.asset, judgment: "已保存的差异")],
            brainstormMarkdown: "", updatedAt: WorkbenchTime.now())
        XCTAssertTrue(model.saveTopic(topic))
        model.openTopic(topic.id)
        let hosting = NSHostingView(rootView: WorkbenchWindow(rememberWindow: false).environmentObject(model))
        hosting.sizingOptions = []
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        defer { window.contentView = nil; window.close() }

        func canvases(in view: NSView) -> [ReaderZoomScrollView] {
            if let canvas = view as? ReaderZoomScrollView { return [canvas] }
            return view.subviews.flatMap { canvases(in: $0) }
        }
        for size in [NSSize(width: 640, height: 560), NSSize(width: 1220, height: 800)] {
            model.typeStep = size.width == 640 ? 4 : 0
            model.isDark = size.width > 640
            window.setFrame(NSRect(origin: CGPoint(x: 50, y: 50), size: size), display: false)
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.12))
            hosting.layoutSubtreeIfNeeded()
            let views = canvases(in: hosting).sorted {
                $0.convert($0.bounds, to: hosting).minX < $1.convert($1.bounds, to: hosting).minX
            }
            XCTAssertEqual(views.count, 2)
            guard views.count == 2 else { return }
            for canvas in views {
                let frame = canvas.convert(canvas.bounds, to: hosting)
                XCTAssertGreaterThan(frame.height, hosting.bounds.height * 0.40,
                                     "大字号窄窗的双图画布必须保留足够的垂直空间，实际为 \(frame.height) pt")
                XCTAssertGreaterThan(frame.width, 100)
                XCTAssertGreaterThanOrEqual(frame.minX, -1)
                XCTAssertLessThanOrEqual(frame.maxX, hosting.bounds.maxX + 1)
                let image = try XCTUnwrap(canvas.annotationView)
                XCTAssertTrue(canvas.documentVisibleRect.insetBy(dx: -1, dy: -1).contains(image.renderedImageRect))
                XCTAssertTrue(image.visibleRect.insetBy(dx: -1, dy: -1).contains(image.renderedImageRect),
                              "默认适合窗口时，外层布局也须让当前原作全幅可见")
            }
            let rightZoom = views[1].magnification
            views[0].setMagnification(2, centeredAt: NSPoint(x: 100, y: 100))
            XCTAssertEqual(views[0].magnification, 2, accuracy: 0.01)
            XCTAssertEqual(views[1].magnification, rightZoom, accuracy: 0.01)
            if size.width == 640 {
                // Crossing the rail breakpoint must preserve both AppKit views and their zoom.
                window.setContentSize(NSSize(width: 900, height: 620))
                hosting.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.08))
                let resized = canvases(in: hosting)
                XCTAssertEqual(resized.count, 2)
                XCTAssertTrue(views.allSatisfy { view in resized.contains { $0 === view } })
                XCTAssertEqual(views[0].magnification, 2, accuracy: 0.01)
                XCTAssertEqual(views[1].magnification, rightZoom, accuracy: 0.01)
                window.setFrame(NSRect(origin: CGPoint(x: 50, y: 50), size: size), display: false)
                hosting.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            }
            views[0].apply(mode: .fit)

            // SwiftUI supplies no accessibility children for an offscreen window. Measure the
            // actual filled primary button at the trailing end of the fixed footer instead.
            let bitmap = try snapshot(hosting)
            let scale = CGFloat(bitmap.pixelsWide) / hosting.bounds.width
            var blue = NSRect.null
            for y in stride(from: bitmap.pixelsHigh - Int(60 * scale), to: bitmap.pixelsHigh, by: 2) {
                for x in stride(from: bitmap.pixelsWide / 2, to: bitmap.pixelsWide, by: 2) {
                    guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                          c.blueComponent > 0.4, c.redComponent < c.blueComponent * 0.4,
                          c.greenComponent < c.blueComponent * 0.8 else { continue }
                    blue = blue.union(NSRect(x: x, y: y, width: 2, height: 2))
                }
            }
            XCTAssertGreaterThan(blue.width / scale, 65)
            XCTAssertGreaterThan(blue.height / scale, 20)
            XCTAssertLessThan(blue.maxX, CGFloat(bitmap.pixelsWide) - scale * 3)
            XCTAssertLessThan(blue.maxY, CGFloat(bitmap.pixelsHigh) - scale * 3)
            if let output = qaOutputDirectory {
                try writePNG(bitmap, named: "topic-pair-\(Int(size.width)).png", to: output)
            }
        }
    }

    func testWorkbenchKeepsNavigationAndReaderSaveReachableAtMinimumWindowSize() throws {
        let fixture = try Fixture()
        addTeardownBlock { try? FileManager.default.removeItem(at: fixture.root) }

        let defaultsName = "local.mkthot.layout-tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        addTeardownBlock { defaults.removePersistentDomain(forName: defaultsName) }
        let model = WorkbenchModel(
            paths: WorkbenchPaths(environment: [
                "MKTHOT_REPOSITORY_ROOT": fixture.root.path,
                "MKTHOT_PRIVATE_DIR": fixture.privateDirectory.path,
            ]),
            defaults: defaults
        )

        let hosting = NSHostingView(rootView: WorkbenchWindow(rememberWindow: false).environmentObject(model))
        hosting.sizingOptions = []
        let window = NSWindow(
            contentRect: NSRect(x: 40, y: 40, width: 640, height: 560),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.colorSpace = .sRGB
        window.contentView = hosting
        layout(hosting, in: window)
        window.setContentSize(NSSize(width: 640, height: 560))
        layout(hosting, in: window)

        XCTAssertEqual(hosting.frame.width, 640, accuracy: 0.5)
        XCTAssertEqual(hosting.frame.height, 560, accuracy: 0.5)

        let deskSnapshot = try snapshot(hosting)
        assertMastheadColor(deskSnapshot, dark: false)
        XCTAssertGreaterThan(
            colorCount(in: deskSnapshot, yFraction: 0..<0.09), 3,
            "顶栏应渲染导航、搜索和主题控件，而非被窄窗裁空"
        )
        XCTAssertGreaterThan(
            colorCount(in: deskSnapshot, yFraction: 0.11..<0.86), 4,
            "桌面主体应渲染展墙和右栏两块独立内容"
        )
        if let outputDirectory = qaOutputDirectory {
            layout(hosting, in: window, size: NSSize(width: 1220, height: 800))
            try writePNG(snapshot(hosting), named: "desktop-wide.png", to: outputDirectory)
            layout(hosting, in: window)
        }

        model.selectCase(Fixture.caseID, asset: Fixture.asset)
        model.readerTab = .notes
        model.focusedNoteID = Fixture.noteID
        layout(hosting, in: window)

        let readerSnapshot = try snapshot(hosting)
        XCTAssertGreaterThan(
            colorCount(in: readerSnapshot, yFraction: 0..<0.09), 3,
            "单案顶部导航和批注编辑器操作应处于视口内"
        )
        XCTAssertGreaterThan(
            colorCount(in: readerSnapshot, yFraction: 0.89..<1), 3,
            "底部 60pt 应渲染固定保存栏和保存操作"
        )
        XCTAssertNotEqual(deskSnapshot.tiffRepresentation, readerSnapshot.tiffRepresentation)
        if let outputDirectory = qaOutputDirectory {
            try writePNG(readerSnapshot, named: "reader-narrow.png", to: outputDirectory)
        }
        XCTAssertEqual(hosting.frame.width, 640, accuracy: 0.5)
        XCTAssertEqual(hosting.frame.height, 560, accuracy: 0.5)

        let canvas = try XCTUnwrap(descendant(ReaderAnnotationImageView.self, in: hosting))
        let sameURL = try XCTUnwrap(model.imageURL(asset: Fixture.asset))
        let original = try XCTUnwrap(canvas.image)
        XCTAssertEqual(original.representations.first?.pixelsWide, 1)
        try XCTUnwrap(readerSnapshot.representation(using: .png, properties: [:])).write(to: sameURL)
        model.reloadCatalog()
        layout(hosting, in: window)
        let refreshed = try XCTUnwrap(descendant(ReaderAnnotationImageView.self, in: hosting))
        XCTAssertEqual(refreshed.image?.representations.first?.pixelsWide, readerSnapshot.pixelsWide,
                       "同一路径替换图片后，正在查看的原图也应重读")
        XCTAssertEqual(model.focusedNoteID, Fixture.noteID)

        model.isDark = true
        model.typeStep = 4
        model.openTopic(nil)
        layout(hosting, in: window)
        let comparison = try snapshot(hosting)
        assertMastheadColor(comparison, dark: true)
        if let outputDirectory = qaOutputDirectory {
            try writePNG(comparison, named: "topics-dark-narrow.png", to: outputDirectory)
        }

        window.contentView = nil
        window.close()
    }

    private var qaOutputDirectory: URL? {
        ProcessInfo.processInfo.environment["MKTHOT_QA_OUTPUT_DIR"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
    }

    private func layout(
        _ hosting: NSHostingView<some View>,
        in window: NSWindow,
        size: NSSize = NSSize(width: 640, height: 560)
    ) {
        window.setFrame(NSRect(origin: NSPoint(x: 40, y: 40), size: size), display: false)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        hosting.layoutSubtreeIfNeeded()
    }

    private func snapshot(_ view: NSView) throws -> NSBitmapImageRep {
        let representation = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: representation)
        XCTAssertGreaterThan(representation.pixelsWide, 0)
        XCTAssertGreaterThan(representation.pixelsHigh, 0)
        return representation
    }

    func testNoImageCaseReleasesCanvasForFullWidthNarrowReader() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = root.appendingPathComponent("repo", isDirectory: true)
        let caseDir = repository.appendingPathComponent("app/content/research-cases", isDirectory: true)
        try FileManager.default.createDirectory(at: caseDir, withIntermediateDirectories: true)
        let index = ResearchCaseIndex(edition: "no-image-test", cases: [.init(id: "no-image-case", file: "no-image.json")], leads: [])
        let emptyCase = ResearchCase(
            id: "no-image-case", title: "无图案例宽读验收", dek: "验证无图案例释放左侧原图栏。",
            question: "没有原图时正文是否占满阅读宽度？",
            sections: [.init(title: "纯文深研", paragraphs: (1...8).map {
                "第 \($0) 段：没有原图时，正文与对比表应释放左侧原图栏并占满整个窄窗宽度，确保长文和横向对照表都舒适可读。"
            }, sourceIds: ["s1"])],
            sources: [.init(id: "s1", title: "示例出处", publisher: "测试", url: "https://example.invalid/s1", note: "测试")],
            channels: [], openQuestions: ["是否清晰？"], visualReferences: [],
            revision: "v2-r1", valueType: "learnable-play", themes: ["测试"],
            webEdition: .init(representativeAsset: "", body: "无图案例正文。"), evidenceBoundary: "测试边界。"
        )
        try JSONEncoder().encode(index).write(to: caseDir.appendingPathComponent("index.json"))
        try JSONEncoder().encode(emptyCase).write(to: caseDir.appendingPathComponent("no-image.json"))
        let domain = "local.mkthot.no-image-layout-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let model = WorkbenchModel(
            paths: WorkbenchPaths(environment: [
                "MKTHOT_REPOSITORY_ROOT": repository.path,
                "MKTHOT_PRIVATE_DIR": root.appendingPathComponent("private").path,
            ]),
            defaults: defaults
        )
        let hosting = NSHostingView(rootView: WorkbenchWindow(rememberWindow: false).environmentObject(model))
        hosting.sizingOptions = []
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.colorSpace = .sRGB
        window.contentView = hosting
        defer { window.contentView = nil; window.close() }
        window.setFrame(NSRect(x: 40, y: 40, width: 640, height: 560), display: false)
        hosting.frame = NSRect(origin: .zero, size: NSSize(width: 640, height: 560))
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(60))
        model.selectCase("no-image-case")
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(60))
        hosting.layoutSubtreeIfNeeded()
        XCTAssertEqual(model.selectedCase?.visualReferences.count, 0)
        XCTAssertNil(descendant(ReaderAnnotationImageView.self, in: hosting))
        let article = try XCTUnwrap(articleScrollView(in: hosting))
        XCTAssertGreaterThan(article.frame.width, hosting.bounds.width * 0.9,
                             "无图案例应释放原图栏，正文和表格占满阅读宽度")
    }

    private func assertMastheadColor(_ image: NSBitmapImageRep, dark: Bool) {
        // The leading margin is always solid ink, even when the station or type size changes.
        // With window.colorSpace = .sRGB, the rendered 8-bit samples match the authored sRGB hex
        // on both sRGB and Display P3 host displays.
        XCTAssertEqual(image.bitsPerSample, 8)
        var samples = [Int](repeating: 0, count: image.samplesPerPixel)
        image.getPixel(&samples, atX: 4, y: 6)
        XCTAssertEqual(Array(samples.prefix(3)), dark ? [30, 100, 232] : [3, 70, 148])
    }

    private func colorCount(in image: NSBitmapImageRep, xFraction: Range<Double> = 0..<1, yFraction: Range<Double>) -> Int {
        var colors = Set<UInt32>()
        let lower = max(0, Int(Double(image.pixelsHigh) * yFraction.lowerBound))
        let upper = min(image.pixelsHigh, Int(Double(image.pixelsHigh) * yFraction.upperBound))
        let step = max(1, image.pixelsWide / 160)
        for y in stride(from: lower, to: upper, by: step) {
            for x in stride(from: Int(Double(image.pixelsWide) * xFraction.lowerBound),
                            to: Int(Double(image.pixelsWide) * xFraction.upperBound), by: step) {
                guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let red = UInt32((color.redComponent * 255).rounded())
                let green = UInt32((color.greenComponent * 255).rounded())
                let blue = UInt32((color.blueComponent * 255).rounded())
                colors.insert((red << 16) | (green << 8) | blue)
                if colors.count > 12 { return colors.count }
            }
        }
        return colors.count
    }

    private func writePNG(_ image: NSBitmapImageRep, named name: String, to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try XCTUnwrap(image.representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
    }
}

private struct Fixture {
    static let caseID = "layout-case"
    static let asset = "layout.png"
    static let noteID = "layout-note"

    let root: URL
    let privateDirectory: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkthot-layout-\(UUID().uuidString)", isDirectory: true)
        privateDirectory = root.appendingPathComponent("private", isDirectory: true)
        let casesDirectory = root.appendingPathComponent("app/content/research-cases", isDirectory: true)
        let assetsDirectory = casesDirectory.appendingPathComponent("materials", isDirectory: true)
        try FileManager.default.createDirectory(at: assetsDirectory, withIntermediateDirectories: true)

        let researchCase = ResearchCase(
            id: Self.caseID,
            title: "窄窗布局合成案例",
            dek: "只用于离屏布局回归。",
            question: "核心操作在 640×560 下是否仍然可达？",
            sections: [ResearchSection(title: "正文", paragraphs: ["合成正文。"], sourceIds: ["s1"])],
            sources: [ResearchSource(id: "s1", title: "合成来源", publisher: "测试", url: "https://example.invalid", note: "离屏测试")],
            channels: [],
            openQuestions: [],
            visualReferences: [VisualReference(
                label: "合成原图",
                observation: "检验原图台和保存栏布局。",
                url: "",
                sourcePageUrl: "",
                asset: Self.asset,
                sha256: "fixture",
                displayRights: "test",
                observedAt: "2026-12-03T00:00:00Z"
            )],
            revision: "r1",
            themes: ["布局"]
        )
        let index = ResearchCaseIndex(
            edition: "layout-test",
            cases: [
                ResearchCaseIndexEntry(id: Self.caseID, file: "layout-case.json"),
                ResearchCaseIndexEntry(id: "layout-case-2", file: "layout-case-2.json"),
            ],
            leads: []
        )
        let encoder = JSONEncoder()
        try encoder.encode(index).write(to: casesDirectory.appendingPathComponent("index.json"))
        try encoder.encode(researchCase).write(to: casesDirectory.appendingPathComponent("layout-case.json"))
        var secondCase = researchCase
        secondCase.id = "layout-case-2"
        secondCase.title = "第二个合成案例"
        try encoder.encode(secondCase).write(to: casesDirectory.appendingPathComponent("layout-case-2.json"))
        try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="))
            .write(to: assetsDirectory.appendingPathComponent("layout.png"))

        let store = PrivateWorkspaceStore(repositoryRoot: root, privateDirectory: privateDirectory)
        try store.refreshCatalog()
        try store.upsertFigureNote(FigureNote(
            id: Self.noteID,
            caseId: Self.caseID,
            caseRevision: "r1",
            asset: Self.asset,
            pin: Pin(x: 0.5, y: 0.5),
            text: "合成批注",
            updatedAt: "2026-12-03T00:00:00Z"
        ))
    }
}
