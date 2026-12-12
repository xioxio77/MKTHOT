import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let mkthotMarkdown = UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText
}

/// The save panel and the round history use the exact same UTF-8 text.
struct MarkdownFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.mkthotMarkdown] }
    let markdown: String

    init(markdown: String) { self.markdown = markdown }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8)
        else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        markdown = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let file = FileWrapper(regularFileWithContents: Data(markdown.utf8))
        file.fileAttributes[FileAttributeKey.posixPermissions.rawValue] = 0o600
        return file
    }
}
