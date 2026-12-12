import AppKit
import ImageIO
import MKTHOTCore
import SwiftUI

enum OriginalImageSource: Sendable {
    case docx(OriginalImage, expectedArchivePath: String?)
    case standalone(OriginalImage)
    case capture(OriginalCapture)

    var id: String {
        switch self {
        case .docx(let image, let path): "docx:\(image.id):\(path ?? "missing")"
        case .standalone(let image): "standalone:\(image.id):\(image.url ?? "missing")"
        case .capture(let capture): "capture:\(capture.id)"
        }
    }
}

struct OriginalImagePage: Identifiable, Sendable {
    let title: String
    let source: OriginalImageSource
    var id: String { source.id }
}

struct OriginalImagePager: Sendable {
    let pages: [OriginalImagePage]
    private(set) var index: Int

    init(title: String, source: OriginalImageSource, pages: [OriginalImagePage]) {
        self.pages = pages.isEmpty ? [OriginalImagePage(title: title, source: source)] : pages
        index = self.pages.firstIndex(where: { $0.source.id == source.id }) ?? 0
    }

    var page: OriginalImagePage { pages[index] }
    var canGoPrevious: Bool { index > 0 }
    var canGoNext: Bool { index + 1 < pages.count }

    mutating func goPrevious() {
        guard canGoPrevious else { return }
        index -= 1
    }

    mutating func goNext() {
        guard canGoNext else { return }
        index += 1
    }
}

private struct LoadedOriginalImage {
    let pageID: String
    let data: Data
}

private struct OriginalImageLoadFailure {
    let pageID: String
    let message: String
}

struct OriginalImageViewer: View {
    @EnvironmentObject private var model: WorkbenchModel
    @Environment(\.dismiss) private var dismiss
    let showsDismissButton: Bool
    @State private var pager: OriginalImagePager
    @State private var loadedImage: LoadedOriginalImage?
    @State private var loadFailure: OriginalImageLoadFailure?
    @State private var zoomMode: ReaderZoomMode = .fit

    init(
        title: String,
        source: OriginalImageSource,
        showsDismissButton: Bool = true,
        pages: [OriginalImagePage] = []
    ) {
        self.showsDismissButton = showsDismissButton
        _pager = State(initialValue: OriginalImagePager(title: title, source: source, pages: pages))
    }

    private var page: OriginalImagePage { pager.page }

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack { titleBlock; Spacer(); headerControls }
                VStack(alignment: .leading, spacing: 8) { titleBlock; headerControls }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(model.palette.surface)
            .overlay(alignment: .bottom) { Divider() }

            if let loadedImage, loadedImage.pageID == page.source.id {
                OriginalDataImageCanvas(
                    data: loadedImage.data,
                    identity: loadedImage.pageID,
                    zoomMode: zoomMode
                )
                    .id(loadedImage.pageID)
                    .accessibilityLabel("原件图片：\(page.title)")
            } else if let loadFailure, loadFailure.pageID == page.source.id {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle").font(.title)
                    Text("图片无法读取").font(.headline)
                    Text(loadFailure.message)
                        .font(model.bodyFont(12))
                        .foregroundStyle(model.palette.muted)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView("正在读取原件图片…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(model.palette.canvas)
        .frame(
            minWidth: showsDismissButton ? 520 : nil,
            minHeight: showsDismissButton ? 420 : nil
        )
        .task(id: page.source.id, loadImage)
        .onExitCommand {
            if showsDismissButton { dismiss() }
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("PERSONAL / READ ONLY")
                .font(model.monoFont(9))
                .foregroundStyle(model.palette.accent)
            Text(page.title)
                .font(model.titleFont(17).weight(.semibold))
                .lineLimit(1)
        }
    }

    private var zoomControls: some View {
        HStack(spacing: 8) {
            Button("适合窗口") { zoomMode = .fit }
            Button("100% 原像素") { zoomMode = .actualPixels }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private var headerControls: some View {
        HStack(spacing: 8) {
            if pager.pages.count > 1 {
                Button("上一张", systemImage: "chevron.left") {
                    pager.goPrevious()
                }
                .disabled(!pager.canGoPrevious)
                .accessibilityLabel("上一张原件配图")
                Text("\(pager.index + 1) / \(pager.pages.count)")
                    .font(model.monoFont(9))
                    .foregroundStyle(model.palette.muted)
                    .accessibilityLabel("第 \(pager.index + 1) 张，共 \(pager.pages.count) 张")
                Button("下一张", systemImage: "chevron.right") {
                    pager.goNext()
                }
                .disabled(!pager.canGoNext)
                .accessibilityLabel("下一张原件配图")
            }
            zoomControls
            if showsDismissButton {
                Button("完成", action: dismiss.callAsFunction)
                    .accessibilityIdentifier("original-image-close")
            }
        }
    }

    @Sendable private func loadImage() async {
        let source = page.source
        let requestedID = source.id
        loadedImage = nil
        loadFailure = nil
        do {
            let loaded: Data
            if case .standalone(let image) = source {
                loaded = try await Self.loadStandalone(image)
            } else {
                loaded = try await Task.detached(priority: .userInitiated) {
                    let reader = OriginalMediaReader()
                    switch source {
                    case .docx(let image, let expectedArchivePath):
                        guard let expectedArchivePath else {
                            throw DOCXImageReaderError.mismatchedArchiveReference
                        }
                        return try reader.read(image, expectedArchivePath: expectedArchivePath)
                    case .capture(let capture): return try reader.read(capture)
                    case .standalone: throw DOCXImageReaderError.archiveUnavailable
                    }
                }.value
            }
            try Task.checkCancellation()
            guard page.source.id == requestedID else { return }
            loadedImage = LoadedOriginalImage(pageID: requestedID, data: loaded)
            loadFailure = nil
        } catch is CancellationError {
            return
        } catch let error as DOCXImageReaderError {
            guard !Task.isCancelled, page.source.id == requestedID else { return }
            loadedImage = nil
            loadFailure = OriginalImageLoadFailure(pageID: requestedID, message: Self.message(for: error))
        } catch {
            guard !Task.isCancelled, page.source.id == requestedID else { return }
            loadedImage = nil
            loadFailure = OriginalImageLoadFailure(pageID: requestedID, message: error.localizedDescription)
        }
    }

    nonisolated private static func loadStandalone(_ image: OriginalImage) async throws -> Data {
        guard let value = image.url else { throw StandaloneImageLoadError.invalidURL }
        let url = value.hasPrefix("/") ? URL(fileURLWithPath: value) : URL(string: value)
        guard let url else { throw StandaloneImageLoadError.invalidURL }
        if url.isFileURL {
            return try await Task.detached(priority: .userInitiated) {
                try OriginalMediaReader().read(OriginalCapture(
                    id: image.id, kind: .screenshot, path: url.path))
            }.value
        }
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw StandaloneImageLoadError.invalidURL
        }
        let limit = OriginalMediaReader().maximumImageBytes
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 30)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode),
              response.mimeType?.lowercased().hasPrefix("image/") == true else {
            throw StandaloneImageLoadError.invalidResponse
        }
        if response.expectedContentLength > Int64(limit) { throw StandaloneImageLoadError.tooLarge }
        var data = Data()
        if response.expectedContentLength > 0 {
            data.reserveCapacity(min(Int(response.expectedContentLength), limit))
        }
        for try await byte in bytes {
            guard data.count < limit else { throw StandaloneImageLoadError.tooLarge }
            data.append(byte)
        }
        try validateStandaloneImage(data)
        return data
    }

    nonisolated private static func validateStandaloneImage(_ data: Data) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let values = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = values[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = values[kCGImagePropertyPixelHeight] as? NSNumber,
              width.int64Value > 0, height.int64Value > 0,
              width.int64Value <= 32_768, height.int64Value <= 32_768,
              width.int64Value <= 120_000_000 / height.int64Value else {
            throw StandaloneImageLoadError.invalidImage
        }
    }

    private static func message(for error: DOCXImageReaderError) -> String {
        switch error {
        case .missingArchiveOrMember: "原件索引缺少 DOCX 路径或图片成员名。"
        case .unsafeArchive, .unsafeMember: "原件索引包含不安全的路径。"
        case .archiveUnavailable: "DOCX 或图片文件当前不可用。"
        case .memberNotFound: "DOCX 中找不到这张图片。"
        case .duplicateMember: "DOCX 中存在重名图片，已停止读取。"
        case .imageTooLarge: "图片超过 64 MB 的安全读取上限。"
        case .imagePixelLimit: "图片像素尺寸超过安全显示上限。"
        case .unsupportedImage: "DOCX 成员不是 macOS 可显示的图片。"
        case .mismatchedArchiveReference: "图片与文章原文件的索引不一致，请重新迁移或核对断链。"
        case .extractionFailed: "DOCX 图片读取失败。"
        }
    }
}

private enum StandaloneImageLoadError: LocalizedError {
    case invalidURL, invalidResponse, tooLarge, invalidImage

    var errorDescription: String? {
        switch self {
        case .invalidURL: "独立图片地址不是可读取的本机文件或 HTTP(S) 链接。"
        case .invalidResponse: "图片链接没有返回可显示的图片。"
        case .tooLarge: "图片超过 64 MB 的安全读取上限。"
        case .invalidImage: "图片格式或像素尺寸不符合安全显示要求。"
        }
    }
}

private struct OriginalDataImageCanvas: NSViewRepresentable {
    let data: Data
    let identity: String
    let zoomMode: ReaderZoomMode

    func makeNSView(context: Context) -> ReaderZoomScrollView {
        let scrollView = ReaderZoomScrollView()
        let imageView = ReaderAnnotationImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        scrollView.documentView = imageView
        scrollView.annotationView = imageView
        return scrollView
    }

    func updateNSView(_ scrollView: ReaderZoomScrollView, context: Context) {
        guard let imageView = scrollView.annotationView else { return }
        if imageView.imagePath != identity {
            scrollView.prepareForDocument(identity: identity)
            imageView.imagePath = identity
            imageView.image = NSImage(data: data)
        }
        imageView.markers = []
        imageView.selectedMarkerID = nil
        scrollView.apply(mode: zoomMode)
        imageView.needsDisplay = true
    }
}
