import MKTHOTCore
import SwiftUI

struct OriginalArticleView: View {
    @EnvironmentObject private var model: WorkbenchModel
    let article: OriginalArticle
    let sourceFile: OriginalFile?
    let images: [OriginalImage]
    @State private var presentedImage: OriginalImage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("PERSONAL / ARTICLE")
                        .font(model.monoFont(10))
                        .foregroundStyle(model.palette.accent)
                    Text(article.title)
                        .font(model.titleFont(28).weight(.semibold))
                    if let question = article.learning?.question, !question.isEmpty {
                        Text(question)
                            .font(model.bodyFont(15))
                            .foregroundStyle(model.palette.muted)
                    }
                }

                ForEach(Array(article.body.enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph)
                        .font(model.bodyFont(14))
                        .lineSpacing(5)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !images.isEmpty {
                    Divider()
                    Text("文中配图 · \(images.count)")
                        .font(model.titleFont(18).weight(.semibold))
                    if sourceFile == nil && images.contains(where: { $0.url == nil }) {
                        Label("文章原文件索引已断链，配图暂不可读取。", systemImage: "exclamationmark.triangle")
                            .font(model.bodyFont(12))
                            .foregroundStyle(.red)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                        ForEach(Array(images.enumerated()), id: \.element.id) { index, image in
                            OriginalImageButton(index: index, image: image) { presentedImage = image }
                        }
                    }
                }

                if !missingImageIDs.isEmpty {
                    Label(
                        "有 \(missingImageIDs.count) 张配图索引已断链：\(missingImageIDs.joined(separator: "、"))",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(model.bodyFont(12))
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                }

                if let boundary = article.boundary, !boundary.isEmpty {
                    Text(boundary)
                        .font(model.bodyFont(11))
                        .foregroundStyle(model.palette.muted)
                        .padding(.top, 8)
                }
            }
            .padding(24)
            .frame(maxWidth: 780, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .sheet(item: $presentedImage) { image in
            OriginalImageViewer(title: image.label ?? image.id, source: source(for: image),
                pages: images.map { OriginalImagePage(title: $0.label ?? $0.id, source: source(for: $0)) })
                .environmentObject(model)
        }
    }

    private func source(for image: OriginalImage) -> OriginalImageSource {
        image.url == nil
            ? .docx(image, expectedArchivePath: sourceFile?.path)
            : .standalone(image)
    }

    private var missingImageIDs: [String] {
        let availableIDs = Set(images.map(\.id))
        return article.imageIds.filter { !availableIDs.contains($0) }
    }
}

private struct OriginalImageButton: View {
    @EnvironmentObject private var model: WorkbenchModel
    let index: Int
    let image: OriginalImage
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "photo.on.rectangle")
                    .font(.title2)
                    .foregroundStyle(model.palette.accent)
                Text(image.label ?? "图 \(index + 1)")
                    .font(model.bodyFont(12))
                    .foregroundStyle(model.palette.ink)
                    .lineLimit(2)
                if let bytes = image.bytes {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                        .font(model.monoFont(9))
                        .foregroundStyle(model.palette.muted)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            .padding(10)
            .background(model.palette.surface)
            .overlay { Rectangle().stroke(model.palette.line) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("查看配图 \(index + 1)：\(image.label ?? image.id)")
    }
}
