import MKTHOTCore
import SwiftUI

struct OriginalDetailView: View {
    let originals: OriginalIndex
    let selection: OriginalSelection?

    var body: some View {
        if let selection {
            switch selection {
            case .article(let id):
                if let article = originals.articles.first(where: { $0.id == id }) {
                    OriginalArticleView(
                        article: article,
                        sourceFile: article.localFileId.flatMap { fileID in
                            originals.files.first(where: { $0.id == fileID })
                        },
                        images: article.imageIds.compactMap { imageID in
                            originals.images.first(where: { $0.id == imageID })
                        }
                    )
                } else { missingView }
            case .capture(let id):
                if let capture = originals.captures.first(where: { $0.id == id }) {
                    OriginalCaptureView(capture: capture)
                } else { missingView }
            case .video(let id):
                if let video = originals.videos.first(where: { $0.id == id }) {
                    OriginalVideoView(video: video)
                } else { missingView }
            }
        } else {
            missingView
        }
    }

    private var missingView: some View {
        VStack(spacing: 10) {
            Image(systemName: "tray").font(.largeTitle)
            Text("还没有可阅读的个人原件").font(.headline)
            Text("点“新增”引用本机照片、截图或外链视频，也可以从桌面迁移旧版文章。")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
