import Foundation
import ImageIO

public enum DOCXImageReaderError: Error, Equatable, Sendable {
    case missingArchiveOrMember
    case unsafeArchive
    case unsafeMember
    case archiveUnavailable
    case memberNotFound
    case duplicateMember
    case imageTooLarge
    case imagePixelLimit
    case unsupportedImage
    case mismatchedArchiveReference
    case extractionFailed(Int32)
}

/// Reads one image directly from a DOCX ZIP package. The bytes stay in memory and
/// no expanded copy is written beside the source document or into the repository.
public struct DOCXImageReader: Sendable {
    public static let defaultMaximumImageBytes = 64 * 1_024 * 1_024

    public let maximumImageBytes: Int

    public init(maximumImageBytes: Int = Self.defaultMaximumImageBytes) {
        self.maximumImageBytes = max(maximumImageBytes, 1)
    }

    public func read(_ image: OriginalImage) throws -> Data {
        guard let archive = image.archive, let member = image.member else {
            throw DOCXImageReaderError.missingArchiveOrMember
        }
        if let declaredBytes = image.bytes, declaredBytes > maximumImageBytes {
            throw DOCXImageReaderError.imageTooLarge
        }
        return try read(archivePath: archive, member: member)
    }

    public func read(_ image: OriginalImage, expectedArchivePath: String) throws -> Data {
        guard let archive = image.archive,
            Self.isSafeAbsolutePath(archive), Self.isSafeAbsolutePath(expectedArchivePath),
            URL(fileURLWithPath: archive).standardizedFileURL.path
                == URL(fileURLWithPath: expectedArchivePath).standardizedFileURL.path
        else {
            throw DOCXImageReaderError.mismatchedArchiveReference
        }
        return try read(image)
    }

    public func read(archivePath: String, member: String) throws -> Data {
        let archiveURL = try validatedArchiveURL(path: archivePath)
        try validate(member: member)

        let listing = try runUnzip(arguments: ["-Z1", archiveURL.path], limit: 4 * 1_024 * 1_024)
        guard let listingText = String(data: listing, encoding: .utf8) else {
            throw DOCXImageReaderError.unsafeArchive
        }
        let matches = listingText.split(whereSeparator: \.isNewline).filter { String($0) == member }
        guard !matches.isEmpty else { throw DOCXImageReaderError.memberNotFound }
        guard matches.count == 1 else { throw DOCXImageReaderError.duplicateMember }

        let data = try runUnzip(arguments: ["-p", archiveURL.path, member], limit: maximumImageBytes)
        try Self.validateImageData(data)
        return data
    }

    private func validatedArchiveURL(path: String) throws -> URL {
        guard Self.isSafeAbsolutePath(path) else {
            throw DOCXImageReaderError.unsafeArchive
        }
        let suppliedURL = URL(fileURLWithPath: path)
        guard suppliedURL.pathExtension.lowercased() == "docx" else {
            throw DOCXImageReaderError.unsafeArchive
        }
        let values: URLResourceValues
        do {
            values = try suppliedURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        } catch {
            throw DOCXImageReaderError.archiveUnavailable
        }
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw DOCXImageReaderError.archiveUnavailable
        }
        return suppliedURL.standardizedFileURL
    }

    private func validate(member: String) throws {
        guard member.hasPrefix("word/media/"),
            !member.hasSuffix("/"),
            !member.contains("\0"),
            !member.contains("\\"),
            !member.contains(where: { "*?[]\r\n".contains($0) })
        else {
            throw DOCXImageReaderError.unsafeMember
        }
        let components = member.split(separator: "/", omittingEmptySubsequences: false)
        guard components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw DOCXImageReaderError.unsafeMember
        }
    }

    private func runUnzip(arguments: [String], limit: Int) throws -> Data {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        var environment = ProcessInfo.processInfo.environment
        for key in ["UNZIP", "UNZIPOPT", "ZIPINFO", "ZIPINFOOPT"] {
            environment.removeValue(forKey: key)
        }
        process.environment = environment
        do {
            try process.run()
        } catch {
            throw DOCXImageReaderError.archiveUnavailable
        }

        var data = Data()
        do {
            while let chunk = try output.fileHandleForReading.read(upToCount: 64 * 1_024), !chunk.isEmpty {
                guard chunk.count <= limit, data.count <= limit - chunk.count else {
                    process.terminate()
                    process.waitUntilExit()
                    throw DOCXImageReaderError.imageTooLarge
                }
                data.append(chunk)
            }
        } catch let error as DOCXImageReaderError {
            throw error
        } catch {
            process.terminate()
            process.waitUntilExit()
            throw DOCXImageReaderError.archiveUnavailable
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw DOCXImageReaderError.extractionFailed(process.terminationStatus)
        }
        return data
    }

    static func validateImageData(_ data: Data) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetCount(source) > 0,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
            let height = properties[kCGImagePropertyPixelHeight] as? NSNumber
        else {
            throw DOCXImageReaderError.unsupportedImage
        }
        let widthValue = width.int64Value
        let heightValue = height.int64Value
        guard widthValue > 0, heightValue > 0,
            widthValue <= 32_768, heightValue <= 32_768,
            widthValue <= 120_000_000 / heightValue
        else {
            throw DOCXImageReaderError.imagePixelLimit
        }
    }

    static func isSafeAbsolutePath(_ path: String) -> Bool {
        guard path.hasPrefix("/"), !path.contains("\0") else { return false }
        return !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." })
    }
}

public struct OriginalMediaReader: Sendable {
    public let maximumImageBytes: Int

    public init(maximumImageBytes: Int = DOCXImageReader.defaultMaximumImageBytes) {
        self.maximumImageBytes = maximumImageBytes
    }

    public func read(_ image: OriginalImage) throws -> Data {
        try DOCXImageReader(maximumImageBytes: maximumImageBytes).read(image)
    }

    public func read(_ image: OriginalImage, expectedArchivePath: String) throws -> Data {
        try DOCXImageReader(maximumImageBytes: maximumImageBytes).read(
            image, expectedArchivePath: expectedArchivePath)
    }

    public func read(_ capture: OriginalCapture) throws -> Data {
        guard DOCXImageReader.isSafeAbsolutePath(capture.path) else {
            throw DOCXImageReaderError.unsafeArchive
        }
        let url = URL(fileURLWithPath: capture.path).standardizedFileURL
        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: [
                .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
            ])
        } catch {
            throw DOCXImageReaderError.archiveUnavailable
        }
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw DOCXImageReaderError.archiveUnavailable
        }
        if let fileSize = values.fileSize, fileSize > maximumImageBytes {
            throw DOCXImageReaderError.imageTooLarge
        }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= maximumImageBytes else { throw DOCXImageReaderError.imageTooLarge }
        try DOCXImageReader.validateImageData(data)
        return data
    }
}
