import Darwin
import Foundation

public enum AtomicJSONStoreError: Error, Equatable, Sendable {
    case cannotCreateDirectory(Int32)
    case cannotCreateTemporaryFile(Int32)
    case cannotWriteTemporaryFile(Int32)
    case cannotSynchronizeTemporaryFile(Int32)
    case cannotSetPermissions(Int32)
    case cannotSynchronizeDirectory(Int32)
    case invalidPermissions(UInt16)
    case invalidFileType
    case invalidFileURL
}

/// Writes private JSON files without exposing a partially written destination.
public enum AtomicJSONStore {
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public static func write<T: Encodable>(_ value: T, to url: URL) throws {
        try write(encoder().encode(value), to: url)
    }

    public static func write(_ data: Data, to url: URL) throws {
        guard url.isFileURL else {
            throw AtomicJSONStoreError.invalidFileURL
        }
        let fileManager = FileManager.default
        let directory = url.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw AtomicJSONStoreError.cannotCreateDirectory(errno)
        }
        try rejectSymbolicLinkOrNonRegularDestination(at: url)

        let temporaryURL = directory.appendingPathComponent(
            ".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        let descriptor = temporaryURL.path.withCString {
            open($0, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, mode_t(0o600))
        }
        guard descriptor >= 0 else {
            throw AtomicJSONStoreError.cannotCreateTemporaryFile(errno)
        }

        var shouldRemoveTemporaryFile = true
        var isDescriptorOpen = true
        defer {
            if isDescriptorOpen { close(descriptor) }
            if shouldRemoveTemporaryFile {
                try? fileManager.removeItem(at: temporaryURL)
            }
        }

        try data.withUnsafeBytes { rawBuffer in
            guard var address = rawBuffer.baseAddress else { return }
            var remaining = rawBuffer.count
            while remaining > 0 {
                let count = Darwin.write(descriptor, address, remaining)
                guard count >= 0 else {
                    if errno == EINTR { continue }
                    throw AtomicJSONStoreError.cannotWriteTemporaryFile(errno)
                }
                address = address.advanced(by: count)
                remaining -= count
            }
        }

        guard fchmod(descriptor, mode_t(0o600)) == 0 else {
            throw AtomicJSONStoreError.cannotSetPermissions(errno)
        }
        guard fsync(descriptor) == 0 else {
            throw AtomicJSONStoreError.cannotSynchronizeTemporaryFile(errno)
        }
        guard close(descriptor) == 0 else {
            throw AtomicJSONStoreError.cannotSynchronizeTemporaryFile(errno)
        }
        isDescriptorOpen = false

        if fileManager.fileExists(atPath: url.path) {
            _ = try fileManager.replaceItemAt(
                url,
                withItemAt: temporaryURL,
                options: .usingNewMetadataOnly
            )
        } else {
            try fileManager.moveItem(at: temporaryURL, to: url)
        }
        shouldRemoveTemporaryFile = false

        try forcePrivatePermissions(at: url)
        try synchronizeDirectory(directory)
        try validatePrivatePermissions(at: url)
    }

    public static func read<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        guard url.isFileURL else {
            throw AtomicJSONStoreError.invalidFileURL
        }
        return try decoder().decode(type, from: Data(contentsOf: url))
    }

    public static func validatePrivatePermissions(at url: URL) throws {
        guard url.isFileURL else {
            throw AtomicJSONStoreError.invalidFileURL
        }
        var metadata = stat()
        guard url.path.withCString({ lstat($0, &metadata) }) == 0 else {
            throw CocoaError(.fileReadUnknown)
        }
        guard metadata.st_mode & S_IFMT == S_IFREG else {
            throw AtomicJSONStoreError.invalidFileType
        }
        let permissions = UInt16(metadata.st_mode & mode_t(0o777))
        guard permissions == 0o600 else {
            throw AtomicJSONStoreError.invalidPermissions(permissions)
        }
    }

    private static func forcePrivatePermissions(at url: URL) throws {
        guard url.path.withCString({ chmod($0, mode_t(0o600)) }) == 0 else {
            throw AtomicJSONStoreError.cannotSetPermissions(errno)
        }
    }

    private static func rejectSymbolicLinkOrNonRegularDestination(at url: URL) throws {
        var metadata = stat()
        let status = url.path.withCString { lstat($0, &metadata) }
        if status == 0 {
            guard metadata.st_mode & S_IFMT == S_IFREG else {
                throw AtomicJSONStoreError.invalidFileType
            }
        } else if errno != ENOENT {
            throw CocoaError(.fileReadUnknown)
        }
    }

    private static func synchronizeDirectory(_ directory: URL) throws {
        let descriptor = directory.path.withCString { open($0, O_RDONLY | O_CLOEXEC) }
        guard descriptor >= 0 else {
            throw AtomicJSONStoreError.cannotSynchronizeDirectory(errno)
        }
        defer { close(descriptor) }
        guard fsync(descriptor) == 0 else {
            throw AtomicJSONStoreError.cannotSynchronizeDirectory(errno)
        }
    }
}
