import CryptoKit
import Foundation

public enum CaseRepositoryError: Error, Equatable, Sendable {
    case directoryMustBeFileURL
    case missingIndex
    case unsafeFileName(String)
    case duplicateCaseID(String)
    case mismatchedCaseID(expected: String, actual: String)
}

extension ResearchCase {
    /// Hashes the case payload while omitting the self-referential `contentHash` field.
    public func calculatedContentHash() throws -> String {
        var payload = self
        payload.contentHash = nil
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return SHA256.hash(data: try encoder.encode(payload))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    /// A stable anchor for private notes even when a legacy case has no authored revision.
    public func anchorRevision() throws -> String {
        if let revision, !revision.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return revision
        }
        if let contentHash, !contentHash.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return contentHash
        }
        return "sha256:" + (try calculatedContentHash())
    }
}

/// Read-only access to the canonical `app/content/research-cases` directory.
public struct CaseRepository: Sendable {
    public let directoryURL: URL

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL.standardizedFileURL
    }

    public func loadIndex() throws -> ResearchCaseIndex {
        let url = try confinedURL(fileName: "index.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw CaseRepositoryError.missingIndex
        }
        return try JSONDecoder().decode(ResearchCaseIndex.self, from: Data(contentsOf: url))
    }

    public func loadCases() throws -> [ResearchCase] {
        let index = try loadIndex()
        var ids = Set<String>()
        return try index.cases.map { entry in
            guard isSafeFileName(entry.file) else {
                throw CaseRepositoryError.unsafeFileName(entry.file)
            }
            guard ids.insert(entry.id).inserted else {
                throw CaseRepositoryError.duplicateCaseID(entry.id)
            }

            let data = try Data(contentsOf: confinedURL(fileName: entry.file))
            let researchCase = try JSONDecoder().decode(ResearchCase.self, from: data)
            guard researchCase.id == entry.id else {
                throw CaseRepositoryError.mismatchedCaseID(expected: entry.id, actual: researchCase.id)
            }
            return researchCase
        }
    }

    public func caseWithID(_ id: String) throws -> ResearchCase? {
        try loadCases().first { $0.id == id }
    }

    private func isSafeFileName(_ file: String) -> Bool {
        !file.isEmpty
            && file == URL(fileURLWithPath: file).lastPathComponent
            && file.hasSuffix(".json")
            && file != "index.json"
    }

    private func confinedURL(fileName: String) throws -> URL {
        guard directoryURL.isFileURL else { throw CaseRepositoryError.directoryMustBeFileURL }
        let resolvedDirectory = directoryURL.resolvingSymlinksInPath().standardizedFileURL
        let candidate = directoryURL.appendingPathComponent(fileName, isDirectory: false)
        let resolvedCandidate = candidate.resolvingSymlinksInPath().standardizedFileURL
        guard resolvedCandidate.deletingLastPathComponent() == resolvedDirectory else {
            throw CaseRepositoryError.unsafeFileName(fileName)
        }
        return resolvedCandidate
    }
}
