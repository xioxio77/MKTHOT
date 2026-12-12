import AppKit
import MKTHOTCore
import SwiftUI

enum ReaderZoomBasis: Equatable {
    case fit
    case actualPixels
}

struct ReaderZoomMode: Equatable {
    let basis: ReaderZoomBasis
    private let resetID = UUID()

    static var fit: ReaderZoomMode { ReaderZoomMode(basis: .fit) }
    static var actualPixels: ReaderZoomMode { ReaderZoomMode(basis: .actualPixels) }
}

struct ReaderPinMarker: Equatable, Identifiable {
    let id: String
    let pin: Pin
    let number: Int
}

struct ReaderImageCanvas: NSViewRepresentable {
    @Environment(\.artworkGeneration) private var generation
    let imageURL: URL?
    let zoomMode: ReaderZoomMode
    let markers: [ReaderPinMarker]
    let selectedMarkerID: String?
    let onCanvasClick: (Pin) -> Void
    let onMarkerClick: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCanvasClick: onCanvasClick, onMarkerClick: onMarkerClick)
    }

    func makeNSView(context: Context) -> ReaderZoomScrollView {
        let scrollView = ReaderZoomScrollView()
        let imageView = ReaderAnnotationImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.onCanvasClick = context.coordinator.onCanvasClick
        imageView.onMarkerClick = context.coordinator.onMarkerClick
        scrollView.documentView = imageView
        scrollView.annotationView = imageView
        return scrollView
    }

    func updateNSView(_ scrollView: ReaderZoomScrollView, context: Context) {
        context.coordinator.onCanvasClick = onCanvasClick
        context.coordinator.onMarkerClick = onMarkerClick

        guard let imageView = scrollView.annotationView else { return }
        imageView.onCanvasClick = context.coordinator.onCanvasClick
        imageView.onMarkerClick = context.coordinator.onMarkerClick
        imageView.markers = markers
        imageView.selectedMarkerID = selectedMarkerID

        let newPath = imageURL?.standardizedFileURL.path
        if imageView.imagePath != newPath || context.coordinator.generation != generation {
            context.coordinator.generation = generation
            scrollView.prepareForDocument(identity: newPath)
            imageView.imagePath = newPath
            imageView.image = imageURL.flatMap(NSImage.init(contentsOf:))
        }
        scrollView.apply(mode: zoomMode)
        imageView.needsDisplay = true
    }

    final class Coordinator {
        var generation: UUID?
        var onCanvasClick: (Pin) -> Void
        var onMarkerClick: (String) -> Void

        init(onCanvasClick: @escaping (Pin) -> Void, onMarkerClick: @escaping (String) -> Void) {
            self.onCanvasClick = onCanvasClick
            self.onMarkerClick = onMarkerClick
        }
    }
}

final class ReaderZoomScrollView: NSScrollView {
    weak var annotationView: ReaderAnnotationImageView?
    private var appliedMode: ReaderZoomMode?
    private var documentIdentity: String?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        drawsBackground = true
        backgroundColor = .clear
        hasHorizontalScroller = true
        hasVerticalScroller = true
        autohidesScrollers = true
        allowsMagnification = true
        minMagnification = 0.15
        maxMagnification = 8
        borderType = .noBorder
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// A new image must never inherit the zoom or pan position of the previous one.
    func prepareForDocument(identity: String?) {
        guard documentIdentity != identity else { return }
        documentIdentity = identity
        appliedMode = nil
        magnification = 1
        contentView.scroll(to: .zero)
        reflectScrolledClipView(contentView)
    }

    func apply(mode: ReaderZoomMode) {
        guard let imageView = annotationView else { return }
        let backingScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1
        let targetSize = Self.documentSize(
            for: mode.basis,
            viewportSize: contentView.frame.size,
            pixelSize: imageView.image?.pixelSize,
            backingScale: backingScale
        )
        if imageView.frame.size != targetSize {
            imageView.frame = NSRect(origin: .zero, size: targetSize)
        }
        if appliedMode != mode {
            magnification = 1
            contentView.scroll(to: .zero)
            reflectScrolledClipView(contentView)
            appliedMode = mode
        }
    }

    static func documentSize(
        for basis: ReaderZoomBasis,
        viewportSize: NSSize,
        pixelSize: NSSize?,
        backingScale: CGFloat
    ) -> NSSize {
        switch basis {
        case .fit:
            return viewportSize
        case .actualPixels:
            let pixels = pixelSize ?? viewportSize
            let safeScale = max(backingScale, 1)
            return NSSize(width: pixels.width / safeScale, height: pixels.height / safeScale)
        }
    }

    override func layout() {
        super.layout()
        if appliedMode?.basis == .fit, let annotationView, magnification == 1 {
            annotationView.frame = NSRect(origin: .zero, size: contentView.frame.size)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard Self.shouldHandleScroll(phase: event.phase, momentumPhase: event.momentumPhase) else { return }
        let change = event.scrollingDeltaY == 0 ? event.scrollingDeltaX : event.scrollingDeltaY
        let multiplier = Self.zoomMultiplier(delta: change, precise: event.hasPreciseScrollingDeltas)
        setMagnification(
            min(max(magnification * multiplier, minMagnification), maxMagnification),
            centeredAt: annotationView?.convert(event.locationInWindow, from: nil) ?? .zero
        )
    }

    static func zoomMultiplier(delta: CGFloat, precise: Bool) -> CGFloat {
        // Trackpad deltas can be large and arrive in dense bursts. Mouse wheels report
        // coarse steps, so they need a stronger response per event. Clamp each event
        // so an unusual driver delta cannot jump directly to the global zoom limit.
        let eventLimit: CGFloat = precise ? 24 : 3
        let clampedDelta = min(max(delta, -eventLimit), eventLimit)
        return exp(clampedDelta * (precise ? 0.0025 : 0.10))
    }

    static func shouldHandleScroll(phase: NSEvent.Phase, momentumPhase: NSEvent.Phase) -> Bool {
        phase != .cancelled && momentumPhase.isEmpty
    }
}

final class ReaderAnnotationImageView: NSImageView {
    var imagePath: String?
    var markers: [ReaderPinMarker] = []
    var selectedMarkerID: String?
    var onCanvasClick: ((Pin) -> Void)?
    var onMarkerClick: ((String) -> Void)?
    private var dragOrigin: NSPoint?
    private var boundsOriginAtDragStart: NSPoint = .zero
    private var pendingClick: NSEvent?
    private var didDrag = false

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard image != nil else { return }
        let rect = renderedImageRect
        for marker in markers {
            draw(marker: marker, in: rect)
        }
    }

    override func mouseDown(with event: NSEvent) {
        if let scrollView = enclosingScrollView {
            pendingClick = event
            dragOrigin = event.locationInWindow
            boundsOriginAtDragStart = scrollView.contentView.bounds.origin
            didDrag = false
        }
    }

    private func performClick(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let rect = renderedImageRect
        if let marker = markers.reversed().first(where: { marker in
            markerRect(marker, in: rect).insetBy(dx: -5, dy: -5).contains(point)
        }) {
            onMarkerClick?(marker.id)
            return
        }
        guard rect.contains(point), rect.width > 0, rect.height > 0 else { return }
        onCanvasClick?(
            Pin(
                x: min(max((point.x - rect.minX) / rect.width, 0), 1),
                y: min(max((point.y - rect.minY) / rect.height, 0), 1)
            ))
    }

    var renderedImageRect: NSRect {
        guard let image, image.size.width > 0, image.size.height > 0 else { return .zero }
        let scale = min(bounds.width / image.size.width, bounds.height / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        return NSRect(
            x: bounds.midX - size.width / 2,
            y: bounds.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragOrigin, let scrollView = enclosingScrollView else {
            super.mouseDragged(with: event)
            return
        }
        let current = event.locationInWindow
        let delta = NSPoint(x: current.x - dragOrigin.x, y: current.y - dragOrigin.y)
        if !didDrag, hypot(delta.x, delta.y) >= 3 {
            didDrag = true
            NSCursor.closedHand.push()
        }
        guard didDrag else { return }
        // The flipped clip view measures distances in document points at the current zoom.
        let clip = scrollView.contentView
        let from = clip.convert(dragOrigin, from: nil)
        let to = clip.convert(current, from: nil)
        var target = clip.bounds
        target.origin.x = boundsOriginAtDragStart.x - (to.x - from.x)
        target.origin.y = boundsOriginAtDragStart.y - (to.y - from.y)
        clip.scroll(to: clip.constrainBoundsRect(target).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    override func mouseUp(with event: NSEvent) {
        guard dragOrigin != nil else {
            super.mouseUp(with: event)
            return
        }
        let click = pendingClick
        dragOrigin = nil
        pendingClick = nil
        if didDrag {
            didDrag = false
            NSCursor.pop()
        } else if let click {
            performClick(with: click)
        }
    }

    private func markerRect(_ marker: ReaderPinMarker, in imageRect: NSRect) -> NSRect {
        let center = NSPoint(
            x: imageRect.minX + imageRect.width * marker.pin.x,
            y: imageRect.minY + imageRect.height * marker.pin.y
        )
        return NSRect(x: center.x - 14, y: center.y - 14, width: 28, height: 28)
    }

    private func draw(marker: ReaderPinMarker, in imageRect: NSRect) {
        let rect = markerRect(marker, in: imageRect)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: rect.midX, y: rect.minY))
        path.line(to: NSPoint(x: rect.maxX, y: rect.midY))
        path.line(to: NSPoint(x: rect.midX, y: rect.maxY))
        path.line(to: NSPoint(x: rect.minX, y: rect.midY))
        path.close()
        (marker.id == selectedMarkerID ? NSColor(calibratedRed: 0.10, green: 0.37, blue: 0.86, alpha: 1) : NSColor(calibratedRed: 0.01, green: 0.27, blue: 0.58, alpha: 1)).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.9).setStroke()
        path.lineWidth = 1
        path.stroke()

        let text = String(format: "%02d", marker.number)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let textSize = text.size(withAttributes: attributes)
        text.draw(
            at: NSPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2),
            withAttributes: attributes
        )
    }
}

private extension NSImage {
    var pixelSize: NSSize {
        guard let representation = representations.max(by: { $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh }),
            representation.pixelsWide > 0, representation.pixelsHigh > 0
        else { return size }
        return NSSize(width: representation.pixelsWide, height: representation.pixelsHigh)
    }
}
