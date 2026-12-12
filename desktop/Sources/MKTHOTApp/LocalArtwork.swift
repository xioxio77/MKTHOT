import AppKit
import ImageIO
import SwiftUI

private struct ArtworkGenerationKey: EnvironmentKey {
    static let defaultValue: UUID? = nil
}

extension EnvironmentValues {
    var artworkGeneration: UUID? {
        get { self[ArtworkGenerationKey.self] }
        set { self[ArtworkGenerationKey.self] = newValue }
    }
}

/// Displays a local image without decoding its full-resolution pixels on the main thread.
struct LocalArtwork<Placeholder: View>: View {
    @Environment(\.artworkGeneration) private var generation
    private let source: ArtworkRequest?
    private let placeholder: () -> Placeholder

    @State private var loadedRequest: ArtworkRequest?
    @State private var artwork: CachedArtwork?

    init(
        url: URL?,
        maxPixelSize: Int,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        if let url, url.isFileURL {
            self.source = ArtworkRequest(
                url: url.standardizedFileURL,
                maxPixelSize: max(1, maxPixelSize))
        } else {
            self.source = nil
        }
        self.placeholder = placeholder
    }

    private var request: ArtworkRequest? {
        var request = source
        request?.generation = generation
        return request
    }

    var body: some View {
        Group {
            if let artwork, loadedRequest == request {
                Image(decorative: artwork.image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else if request != nil, loadedRequest != request {
                ProgressView().controlSize(.small).accessibilityLabel("正在读取原图")
            } else {
                placeholder()
            }
        }
        .task(id: request) {
            guard let request else {
                loadedRequest = nil
                artwork = nil
                return
            }

            if let cached = ArtworkCache.shared.value(for: request.cacheKey) {
                guard !Task.isCancelled else { return }
                artwork = cached
                loadedRequest = request
                return
            }

            let decoded = await Task.detached(priority: .userInitiated) {
                ArtworkCache.shared.decode(request)
            }.value
            guard !Task.isCancelled, self.request == request else { return }
            artwork = decoded
            loadedRequest = request
        }
    }
}

private struct ArtworkRequest: Hashable, Sendable {
    let url: URL
    let maxPixelSize: Int
    var generation: UUID?

    var cacheKey: NSString {
        "\(generation?.uuidString ?? "")\u{0}\(url.path)\u{0}\(maxPixelSize)" as NSString
    }
}

private final class CachedArtwork: NSObject, @unchecked Sendable {
    let image: CGImage
    let cost: Int

    init(image: CGImage) {
        self.image = image
        self.cost = image.width * image.height * 4
    }
}

final class ArtworkCache: @unchecked Sendable {
    static let shared = ArtworkCache()

    private let cache = NSCache<NSString, CachedArtwork>()

    private init() {
        cache.countLimit = 48
        cache.totalCostLimit = 128 * 1_024 * 1_024
    }

    static func clear() { shared.cache.removeAllObjects() }

    fileprivate func value(for key: NSString) -> CachedArtwork? {
        cache.object(forKey: key)
    }

    fileprivate func decode(_ request: ArtworkRequest) -> CachedArtwork? {
        if let cached = value(for: request.cacheKey) { return cached }

        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(request.url as CFURL, sourceOptions) else {
            return nil
        }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: request.maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(
            source,
            0,
            thumbnailOptions as CFDictionary)
        else {
            return nil
        }

        let decoded = CachedArtwork(image: image)
        cache.setObject(decoded, forKey: request.cacheKey, cost: decoded.cost)
        return decoded
    }
}
