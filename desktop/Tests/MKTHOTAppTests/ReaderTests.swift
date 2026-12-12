import AppKit
import XCTest

@testable import MKTHOTApp
@testable import MKTHOTCore

@MainActor
final class ReaderTests: XCTestCase {
    func testArticleMarkdownParsesTableListAndFigureAnchors() {
        let source = """
        | 图号 | 观察 |
        |---|---|
        | [ 图 01 ] | **醒目** |
        """
        XCTAssertEqual(ArticleMarkdownParser.blocks(from: source), [
            .table(headers: ["图号", "观察"], rows: [["[ 图 01 ]", "**醒目**"]])
        ])
        XCTAssertEqual(ArticleMarkdownParser.blocks(from: "- 「动作」：打开 `workbuddy.md`\n- 「结果」：完成配置"), [
            .unorderedList(["「动作」：打开 `workbuddy.md`", "「结果」：完成配置"])
        ])
        let attributed = ArticleMarkdownParser.attributed(
            from: "**看 [ 图 01 ]**，代码 `[ 图 02 ]`，越界 [ 图 03 ]。", figureCount: 2)
        let runs = attributed.runs.map { run in
            (text: String(attributed[run.range].characters), intent: run.inlinePresentationIntent, link: run.link)
        }
        let linked = runs.first { $0.text == "[ 图 01 ]" }
        XCTAssertEqual(linked?.link?.absoluteString, "mkthot-figure://1")
        XCTAssertTrue(linked?.intent?.contains(.stronglyEmphasized) == true, "图号链接须保留外层加粗")
        let coded = runs.first { $0.text == "[ 图 02 ]" }
        XCTAssertNil(coded?.link, "行内代码中的图号不能变成原图链接")
        XCTAssertTrue(coded?.intent?.contains(.code) == true)
        XCTAssertFalse(runs.contains { $0.link?.absoluteString == "mkthot-figure://3" })
    }

    func testTextHighlightOccurrenceFindsExactParagraphIncludingRepeatedSubstring() {
        let paragraphs = ["目标在这一段出现。目标又出现。", "第二段目标", "目标"]
        XCTAssertEqual(ArticleMarkdownParser.paragraphIndex(of: "目标", occurrence: 0, in: paragraphs), 0)
        XCTAssertEqual(ArticleMarkdownParser.paragraphIndex(of: "目标", occurrence: 1, in: paragraphs), 0)
        XCTAssertEqual(ArticleMarkdownParser.paragraphIndex(of: "目标", occurrence: 2, in: paragraphs), 1)
        XCTAssertEqual(ArticleMarkdownParser.paragraphIndex(of: "目标", occurrence: 3, in: paragraphs), 2)
        XCTAssertEqual(ArticleMarkdownParser.occurrence(of: "目标", beforeParagraph: 2, in: paragraphs), 3)
    }

    func testParagraphAnnotationPersistsSearchesWithdrawsAndRestores() throws {
        let privateDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: privateDirectory) }
        let model = WorkbenchModel(paths: WorkbenchPaths(environment: ["MKTHOT_PRIVATE_DIR": privateDirectory.path]))
        let item = try XCTUnwrap(model.cases.first(where: { !$0.sections.isEmpty && !$0.sections[0].paragraphs.isEmpty }))
        let quote = item.sections[0].paragraphs[0]
        let mark = TextHighlight(id: "paragraph-mark", caseId: item.id,
            caseRevision: try item.anchorRevision(), sectionIndex: 0, quote: quote, occurrence: 0,
            comment: "只在私人工作区检索", linkedAsset: item.visualReferences.first?.asset,
            updatedAt: "2026-12-04T00:00:00Z")

        XCTAssertTrue(model.saveHighlight(mark))
        XCTAssertEqual(model.search("私人工作区检索").map(\.kind), ["正文批注"])
        XCTAssertTrue(model.setHighlightWithdrawn(true, highlightID: mark.id))
        XCTAssertTrue(model.search("私人工作区检索").isEmpty)
        XCTAssertEqual(model.workspace.textHighlights.first?.editHistory.count, 1)
        XCTAssertTrue(model.setHighlightWithdrawn(false, highlightID: mark.id))
        XCTAssertEqual(model.workspace.textHighlights.first?.editHistory.count, 2)
        XCTAssertEqual(model.search("私人工作区检索").map(\.kind), ["正文批注"])
    }

    func testArticleInteractionRoutesUseTheSameModelHandlersAsNativeControls() throws {
        let privateDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: privateDirectory) }
        let model = WorkbenchModel(paths: WorkbenchPaths(environment: ["MKTHOT_PRIVATE_DIR": privateDirectory.path]))
        let illustrated = try XCTUnwrap(model.cases.first {
            $0.visualReferences.count >= 2 && !$0.sources.isEmpty && !$0.sections.isEmpty
                && !$0.sections[0].paragraphs.isEmpty
        })
        model.selectCase(illustrated.id)

        XCTAssertTrue(model.openArticleURL(try XCTUnwrap(URL(string: "mkthot-figure://2")), in: illustrated))
        XCTAssertEqual(model.selectedAsset, illustrated.visualReferences[1].asset)
        XCTAssertEqual(model.articleURLRoute(try XCTUnwrap(URL(string: "mkthot-figure://2")), in: illustrated), .figure)
        for address in ["https://example.com/正文", "http://example.com", "HTTPS://example.com"] {
            XCTAssertEqual(model.articleURLRoute(try XCTUnwrap(URL(string: address)), in: illustrated), .web)
        }
        for address in ["mkthot-figure://99", "mkthot-other://1", "file:///tmp/1", "mailto:user@example.com", "https:missing-host"] {
            XCTAssertEqual(model.articleURLRoute(try XCTUnwrap(URL(string: address)), in: illustrated), .blocked)
        }
        let selected = model.selectedAsset
        XCTAssertFalse(model.openArticleURL(try XCTUnwrap(URL(string: "mkthot-figure://99")), in: illustrated))
        XCTAssertEqual(model.selectedAsset, selected, "越界图号不能改变当前原图")

        let sourceID = illustrated.sources[0].id
        XCTAssertTrue(model.openSource(sourceID, in: illustrated))
        XCTAssertEqual(model.readerTab, .sources)
        XCTAssertEqual(model.focusedSourceID, sourceID)

        let quote = illustrated.sections[0].paragraphs[0]
        let mark = TextHighlight(id: "route-highlight", caseId: illustrated.id,
            caseRevision: try illustrated.anchorRevision(), sectionIndex: 0, quote: quote, occurrence: 0,
            comment: "路由验证", updatedAt: "2026-12-04T00:00:00Z")
        XCTAssertTrue(model.saveHighlight(mark))
        model.readerTab = .article
        XCTAssertEqual(model.selectedCaseID, illustrated.id, "验证当前已在同案正文")
        XCTAssertTrue(model.openTextHighlight(mark))
        XCTAssertEqual(model.readerTab, .article)
        XCTAssertEqual(model.focusedHighlightID, mark.id)
        XCTAssertEqual(ArticleMarkdownParser.paragraphIndex(of: mark.quote, occurrence: mark.occurrence,
            in: illustrated.sections[0].paragraphs), 0)
        let firstRequest = model.articleJumpRequest
        XCTAssertTrue(model.openTextHighlight(mark), "同一条检索结果可重复请求定位")
        XCTAssertNotEqual(model.articleJumpRequest, firstRequest,
            "重复点击同一批注也必须发出新的滚动请求")
        XCTAssertEqual(model.focusedHighlightID, mark.id)

        let emptyRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: emptyRoot) }
        let emptyRepo = emptyRoot.appendingPathComponent("repo", isDirectory: true)
        let emptyDir = emptyRepo.appendingPathComponent("app/content/research-cases", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)
        let emptyCase = ResearchCase(
            id: "synthetic-no-image", title: "无图案例", dek: "测试无图锚点回退", question: "无图时点图号？",
            sections: [.init(title: "节一", paragraphs: ["无图正文 [ 图 01 ]"], sourceIds: [])],
            sources: [], channels: [], openQuestions: [], visualReferences: []
        )
        try JSONEncoder().encode(ResearchCaseIndex(edition: "test", cases: [.init(id: emptyCase.id, file: "empty.json")], leads: []))
            .write(to: emptyDir.appendingPathComponent("index.json"))
        try JSONEncoder().encode(emptyCase).write(to: emptyDir.appendingPathComponent("empty.json"))
        let emptyModel = WorkbenchModel(paths: WorkbenchPaths(environment: [
            "MKTHOT_REPOSITORY_ROOT": emptyRepo.path,
            "MKTHOT_PRIVATE_DIR": emptyRoot.appendingPathComponent("private").path,
        ]))
        emptyModel.inDarkroom = true
        emptyModel.selectCase(emptyCase.id)
        XCTAssertFalse(emptyModel.inDarkroom)
        XCTAssertNil(emptyModel.selectedAsset)
        XCTAssertFalse(emptyModel.openArticleURL(try XCTUnwrap(URL(string: "mkthot-figure://1")), in: emptyCase))
        XCTAssertNil(emptyModel.selectedAsset, "无图案例点击图号不能产生选中素材")
    }

    func testUnsavedNotesRemainSeparatedByAsset() {
        let drafts = ReaderDrafts()
        let first = drafts.createNote(caseID: "case", asset: "a.png", pin: Pin(x: 0.2, y: 0.3))
        drafts.updateNote(caseID: "case", asset: "a.png", noteID: first.id, text: "第一张图")
        let second = drafts.createNote(caseID: "case", asset: "b.png", pin: Pin(x: 0.7, y: 0.8))
        drafts.updateNote(caseID: "case", asset: "b.png", noteID: second.id, text: "第二张图")

        XCTAssertEqual(drafts.notes(caseID: "case", asset: "a.png").map(\.text), ["第一张图"])
        XCTAssertEqual(drafts.notes(caseID: "case", asset: "b.png").map(\.text), ["第二张图"])
        XCTAssertEqual(drafts.notes(caseID: "other", asset: "a.png"), [])
    }

    func testMultipleBrainstormDraftsDoNotOverwriteEachOther() {
        let drafts = ReaderDrafts()
        let first = drafts.brainstorm(existing: nil, caseID: "case", anchorAsset: "first.png")
        let second = drafts.brainstorm(existing: nil, caseID: "case", anchorAsset: "second.png")
        drafts.updateBrainstorm(id: first.id, title: "方向一", body: "A")
        drafts.updateBrainstorm(id: second.id, title: "方向二", body: "B")

        XCTAssertEqual(drafts.brainstorm(id: first.id)?.title, "方向一")
        XCTAssertEqual(drafts.brainstorm(id: first.id)?.body, "A")
        XCTAssertEqual(drafts.brainstorm(id: second.id)?.title, "方向二")
        XCTAssertEqual(drafts.brainstorm(id: second.id)?.body, "B")
        XCTAssertEqual(drafts.brainstorms(caseID: "case").map(\.id), [first.id, second.id])
        XCTAssertEqual(drafts.brainstorm(id: first.id)?.anchorAsset, "first.png")
        XCTAssertEqual(drafts.brainstorm(id: second.id)?.anchorAsset, "second.png")
        XCTAssertTrue(drafts.brainstorms(caseID: "other").isEmpty)
    }

    func testOpeningSavedBrainstormByIDLoadsItsOwnContent() {
        let drafts = ReaderDrafts()
        let first = Brainstorm(
            id: "one", title: "第一条", bodyMarkdown: "正文一", caseIds: ["case"],
            updatedAt: "2026-12-03T00:00:00Z"
        )
        let second = Brainstorm(
            id: "two", title: "第二条", bodyMarkdown: "正文二", caseIds: ["case"],
            updatedAt: "2026-12-03T00:00:01Z"
        )
        _ = drafts.brainstorm(existing: first, caseID: "case", anchorAsset: nil)
        _ = drafts.brainstorm(existing: second, caseID: "case", anchorAsset: nil)

        XCTAssertEqual(drafts.brainstorm(id: "one")?.body, "正文一")
        XCTAssertEqual(drafts.brainstorm(id: "two")?.body, "正文二")
        XCTAssertEqual(drafts.brainstorms(caseID: "case").map(\.id), ["one", "two"])
    }

    func testPreparingSavedNoteKeepsExistingUnsavedText() {
        let drafts = ReaderDrafts()
        let note = FigureNote(
            id: "note", caseId: "case", caseRevision: "r1", asset: "a.png",
            pin: Pin(x: 0.5, y: 0.5), text: "已保存", updatedAt: "2026-12-03T00:00:00Z"
        )
        drafts.prepare(note: note)
        drafts.updateNote(caseID: "case", asset: "a.png", noteID: note.id, text: "未保存修改")
        drafts.prepare(note: note)

        XCTAssertEqual(drafts.note(caseID: "case", asset: "a.png", noteID: note.id)?.text, "未保存修改")
    }

    func testImageGeometryPinningRetinaSizingAndFitReset() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 400),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        let scrollView = ReaderZoomScrollView(frame: window.contentView!.bounds)
        scrollView.autoresizingMask = [.width, .height]
        let imageView = ReaderAnnotationImageView(frame: scrollView.bounds)
        imageView.image = twoToOneImage()
        scrollView.documentView = imageView
        scrollView.annotationView = imageView
        window.contentView = scrollView
        scrollView.layoutSubtreeIfNeeded()
        scrollView.apply(mode: .fit)

        XCTAssertEqual(imageView.renderedImageRect.minY, 100, accuracy: 0.5)
        XCTAssertEqual(imageView.renderedImageRect.height, 200, accuracy: 0.5)

        var pins: [Pin] = []
        imageView.onCanvasClick = { pins.append($0) }
        imageView.mouseDown(with: try mouseEvent(.leftMouseDown, location: NSPoint(x: 200, y: 50)))
        imageView.mouseUp(with: try mouseEvent(.leftMouseUp, location: NSPoint(x: 200, y: 50)))
        XCTAssertTrue(pins.isEmpty, "图像 letterbox 留白不能产生钉点")

        imageView.mouseDown(with: try mouseEvent(.leftMouseDown, location: NSPoint(x: 200, y: 200)))
        imageView.mouseUp(with: try mouseEvent(.leftMouseUp, location: NSPoint(x: 200, y: 200)))
        XCTAssertEqual(pins.count, 1)
        XCTAssertEqual(pins[0].x, 0.5, accuracy: 0.001)
        XCTAssertEqual(pins[0].y, 0.5, accuracy: 0.001)

        imageView.mouseDown(with: try mouseEvent(.leftMouseDown, location: NSPoint(x: 210, y: 210)))
        imageView.mouseDragged(with: try mouseEvent(.leftMouseDragged, location: NSPoint(x: 240, y: 240)))
        imageView.mouseUp(with: try mouseEvent(.leftMouseUp, location: NSPoint(x: 240, y: 240)))
        XCTAssertEqual(pins.count, 1, "拖拽平移不能误产生批注")

        let actual = ReaderZoomScrollView.documentSize(
            for: .actualPixels,
            viewportSize: NSSize(width: 400, height: 400),
            pixelSize: NSSize(width: 1200, height: 800),
            backingScale: 2
        )
        XCTAssertEqual(actual, NSSize(width: 600, height: 400))

        scrollView.magnification = 2
        scrollView.contentView.scroll(to: NSPoint(x: 80, y: 80))
        let grab = NSPoint(x: 180, y: 160)
        let destination = NSPoint(x: 220, y: 184)
        let grabbedPixel = imageView.convert(grab, from: nil)
        imageView.mouseDown(with: try mouseEvent(.leftMouseDown, location: grab))
        imageView.mouseDragged(with: try mouseEvent(.leftMouseDragged, location: destination))
        imageView.mouseUp(with: try mouseEvent(.leftMouseUp, location: destination))
        let afterPan = imageView.convert(destination, from: nil)
        XCTAssertEqual(afterPan.x, grabbedPixel.x, accuracy: 1, "横向拖拽应保持抓住的像素在鼠标下")
        XCTAssertEqual(afterPan.y, grabbedPixel.y, accuracy: 1, "纵向拖拽应兼容翻转坐标与缩放倍率")
        scrollView.apply(mode: .fit)
        XCTAssertEqual(scrollView.magnification, 1, accuracy: 0.001)
    }

    private func twoToOneImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 200, height: 100))
        image.lockFocus()
        NSColor.blue.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 200, height: 100)).fill()
        image.unlockFocus()
        return image
    }

    private func mouseEvent(_ type: NSEvent.EventType, location: NSPoint) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type,
                location: location,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: type == .leftMouseUp ? 0 : 1
            )
        )
    }
}
