import AppKit
import MKTHOTCore
import SwiftUI
import XCTest
@testable import MKTHOTApp

@MainActor
final class ReaderCanvasInteractionTests: XCTestCase {
    func testMountedCanvasChangingImageURLResetsActualPixelCanvasAfterLayout() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkthot-reader-switch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let firstURL = directory.appendingPathComponent("01.png")
        let secondURL = directory.appendingPathComponent("02.png")
        try makePNG(width: 800, height: 600, byte: 0x52).write(to: firstURL)
        try makePNG(width: 900, height: 700, byte: 0xA7).write(to: secondURL)

        let state = CanvasSwitchState(imageURL: firstURL)
        let host = NSHostingView(rootView: CanvasSwitchHarness(state: state))
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: 240, height: 180)
        let window = NSWindow(
            contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer {
            window.contentView = nil
            window.close()
        }
        try await settle(host)

        let originalScroll = try XCTUnwrap(descendant(ReaderZoomScrollView.self, in: host))
        originalScroll.magnification = 2
        originalScroll.contentView.scroll(to: NSPoint(x: 70, y: 55))
        originalScroll.reflectScrolledClipView(originalScroll.contentView)
        XCTAssertNotEqual(originalScroll.contentView.bounds.origin, .zero)

        state.imageURL = secondURL
        try await settle(host)

        let updatedScroll = try XCTUnwrap(descendant(ReaderZoomScrollView.self, in: host))
        XCTAssertTrue(originalScroll === updatedScroll, "切图应更新既有画布，而非依赖重建视图偶然复位")
        XCTAssertEqual(updatedScroll.magnification, 1, accuracy: 0.001)
        XCTAssertEqual(updatedScroll.contentView.bounds.origin.x, 0, accuracy: 0.001)
        XCTAssertEqual(updatedScroll.contentView.bounds.origin.y, 0, accuracy: 0.001)
        XCTAssertGreaterThan(updatedScroll.documentView?.frame.width ?? 0, updatedScroll.contentView.frame.width)
        XCTAssertGreaterThan(updatedScroll.documentView?.frame.height ?? 0, updatedScroll.contentView.frame.height)
    }

    func testChangingDocumentResetsMagnificationAndScrollOrigin() {
        let scrollView = ReaderZoomScrollView(frame: NSRect(x: 0, y: 0, width: 240, height: 180))
        let imageView = ReaderAnnotationImageView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        scrollView.documentView = imageView
        scrollView.annotationView = imageView

        scrollView.prepareForDocument(identity: "figure-01")
        scrollView.magnification = 2
        scrollView.contentView.scroll(to: NSPoint(x: 110, y: 80))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        XCTAssertNotEqual(scrollView.contentView.bounds.origin, .zero)

        scrollView.prepareForDocument(identity: "figure-02")

        XCTAssertEqual(scrollView.magnification, 1, accuracy: 0.001)
        XCTAssertEqual(scrollView.contentView.bounds.origin.x, 0, accuracy: 0.001)
        XCTAssertEqual(scrollView.contentView.bounds.origin.y, 0, accuracy: 0.001)
    }

    func testPreparingSameDocumentPreservesCurrentView() {
        let scrollView = ReaderZoomScrollView(frame: NSRect(x: 0, y: 0, width: 240, height: 180))
        let imageView = ReaderAnnotationImageView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        scrollView.documentView = imageView
        scrollView.annotationView = imageView

        scrollView.prepareForDocument(identity: "figure-01")
        scrollView.magnification = 1.8
        scrollView.prepareForDocument(identity: "figure-01")

        XCTAssertEqual(scrollView.magnification, 1.8, accuracy: 0.001)
    }

    func testTrackpadZoomUsesGentlerCurveThanMouseWheel() {
        let trackpad = ReaderZoomScrollView.zoomMultiplier(delta: 10, precise: true)
        let mouse = ReaderZoomScrollView.zoomMultiplier(delta: 10, precise: false)

        XCTAssertGreaterThan(trackpad, 1)
        XCTAssertLessThan(trackpad, 1.03)
        XCTAssertGreaterThan(mouse, trackpad)
        XCTAssertEqual(
            ReaderZoomScrollView.zoomMultiplier(delta: -10, precise: true),
            1 / trackpad,
            accuracy: 0.000_001
        )
        XCTAssertEqual(
            ReaderZoomScrollView.zoomMultiplier(delta: 10_000, precise: true),
            ReaderZoomScrollView.zoomMultiplier(delta: 24, precise: true),
            accuracy: 0.000_001
        )
        XCTAssertEqual(
            ReaderZoomScrollView.zoomMultiplier(delta: -10_000, precise: true),
            ReaderZoomScrollView.zoomMultiplier(delta: -24, precise: true),
            accuracy: 0.000_001
        )
        XCTAssertEqual(
            ReaderZoomScrollView.zoomMultiplier(delta: 10_000, precise: false),
            ReaderZoomScrollView.zoomMultiplier(delta: 3, precise: false),
            accuracy: 0.000_001
        )
        XCTAssertEqual(
            ReaderZoomScrollView.zoomMultiplier(delta: -10_000, precise: false),
            ReaderZoomScrollView.zoomMultiplier(delta: -3, precise: false),
            accuracy: 0.000_001
        )
    }

    func testMomentumAndCancelledScrollEventsAreIgnored() {
        XCTAssertTrue(ReaderZoomScrollView.shouldHandleScroll(phase: .changed, momentumPhase: []))
        XCTAssertFalse(ReaderZoomScrollView.shouldHandleScroll(phase: [], momentumPhase: .changed))
        XCTAssertFalse(ReaderZoomScrollView.shouldHandleScroll(phase: .cancelled, momentumPhase: []))
    }

    func testOriginalImagePagerKeepsTitleAndSourceInSyncAcrossRapidNavigation() {
        let first = OriginalCapture(id: "one", kind: .photo, path: "/tmp/one.png", title: "第一张")
        let second = OriginalCapture(id: "two", kind: .photo, path: "/tmp/two.png", title: "第二张")
        let third = OriginalCapture(id: "three", kind: .photo, path: "/tmp/three.png", title: "第三张")
        let pages = [
            OriginalImagePage(title: "第一张", source: .capture(first)),
            OriginalImagePage(title: "第二张", source: .capture(second)),
            OriginalImagePage(title: "第三张", source: .capture(third)),
        ]
        var pager = OriginalImagePager(title: "第二张", source: .capture(second), pages: pages)

        XCTAssertEqual(pager.index, 1)
        XCTAssertEqual(pager.page.title, "第二张")
        XCTAssertEqual(pager.page.source.id, "capture:two")
        pager.goNext()
        pager.goNext()
        XCTAssertEqual(pager.index, 2, "到末张后继续点击不得越界")
        XCTAssertEqual(pager.page.title, "第三张")
        XCTAssertEqual(pager.page.source.id, "capture:three")
        pager.goPrevious()
        XCTAssertEqual(pager.page.title, "第二张")
        XCTAssertEqual(pager.page.source.id, "capture:two")
    }

    private func settle(_ view: NSView) async throws {
        for _ in 0..<6 {
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    private func descendant<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        view as? T ?? view.subviews.lazy.compactMap { self.descendant(type, in: $0) }.first
    }

    private func makePNG(width: Int, height: Int, byte: UInt8) throws -> Data {
        let bitmap = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            )
        )
        let bytes = try XCTUnwrap(bitmap.bitmapData)
        bytes.initialize(repeating: byte, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }
}

@MainActor
private final class CanvasSwitchState: ObservableObject {
    @Published var imageURL: URL
    init(imageURL: URL) { self.imageURL = imageURL }
}

private struct CanvasSwitchHarness: View {
    @ObservedObject var state: CanvasSwitchState
    let zoomMode = ReaderZoomMode.actualPixels

    var body: some View {
        ReaderImageCanvas(
            imageURL: state.imageURL,
            zoomMode: zoomMode,
            markers: [],
            selectedMarkerID: nil,
            onCanvasClick: { _ in },
            onMarkerClick: { _ in }
        )
    }
}
