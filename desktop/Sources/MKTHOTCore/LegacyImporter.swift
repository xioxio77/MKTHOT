import CryptoKit
import Foundation

public indirect enum LegacyJSONValue: Codable, Sendable, Equatable {
    case string(String)
    case integer(Int64)
    case decimal(Decimal)
    case bool(Bool)
    case object([String: LegacyJSONValue])
    case array([LegacyJSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .integer(value)
        } else if let value = try? container.decode(Decimal.self) {
            self = .decimal(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([LegacyJSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: LegacyJSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .decimal(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}

public struct LegacyRecordGroup: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var items: [LegacyJSONValue]
    public var sourceWasArray: Bool

    public init(id: String, items: [LegacyJSONValue], sourceWasArray: Bool = true) {
        self.id = id
        self.items = items
        self.sourceWasArray = sourceWasArray
    }

    private enum CodingKeys: String, CodingKey { case id, items, sourceWasArray }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        items = try container.decode([LegacyJSONValue].self, forKey: .items)
        sourceWasArray = try container.decodeIfPresent(Bool.self, forKey: .sourceWasArray) ?? true
    }
}

public struct LegacyImportReport: Codable, Sendable, Equatable {
    public var source: String
    public var importedArticleCount: Int
    public var importedImageCount: Int
    public var importedFileCount: Int
    public var importedReadIdCount: Int
    public var mappedRecordCount: Int
    public var archivedRecordGroupCount: Int
    public var alreadyImported: Bool

    public init(
        source: String, importedArticleCount: Int = 0, importedImageCount: Int = 0,
        importedFileCount: Int = 0, importedReadIdCount: Int = 0, mappedRecordCount: Int = 0,
        archivedRecordGroupCount: Int = 0, alreadyImported: Bool = false
    ) {
        self.source = source
        self.importedArticleCount = importedArticleCount
        self.importedImageCount = importedImageCount
        self.importedFileCount = importedFileCount
        self.importedReadIdCount = importedReadIdCount
        self.mappedRecordCount = mappedRecordCount
        self.archivedRecordGroupCount = archivedRecordGroupCount
        self.alreadyImported = alreadyImported
    }
}

public enum LegacyImporterError: Error, Equatable, Sendable {
    case invalidRoot
    case sourceMustBeFileURL
    case unsupportedImportsField(String)
    case conflictingID(collection: String, id: String)
    case conflictingRecordGroup(String)
    case missingImageReference(articleID: String, imageID: String)
    case missingFileReference(articleID: String)
    case mismatchedFileReference(articleID: String)
    case mismatchedImageArchive(articleID: String, imageID: String)
    case mismatchedImageReference(articleID: String, imageID: String)
}

public struct LegacyImporter: Sendable {
    public init() {}

    /// Reads user-supplied legacy files once and commits all supplied inputs in one transaction.
    public func importFiles(importsURL: URL? = nil, recordsURL: URL? = nil, into store: PrivateWorkspaceStore)
        throws -> [LegacyImportReport]
    {
        guard importsURL?.isFileURL != false, recordsURL?.isFileURL != false else {
            throw LegacyImporterError.sourceMustBeFileURL
        }
        let importsData = try importsURL.map { try Data(contentsOf: $0) }
        let recordsData = try recordsURL.map { try Data(contentsOf: $0) }
        let imports = try importsData.map(decodeImports)
        let records = try recordsData.map(decodeRecords)
        let importsMarker = importsData.map { "imports:\(fingerprint($0))" }
        let recordsMarker = recordsData.map { "records:\(fingerprint($0))" }
        var reports: [LegacyImportReport] = []

        try store.transaction { workspace in
            if let imports, let importsMarker {
                if workspace.legacyImports.contains(importsMarker) {
                    reports.append(LegacyImportReport(source: "imports.json", alreadyImported: true))
                } else {
                    let report = try merge(imports, into: &workspace)
                    workspace.legacyImports.append(importsMarker)
                    reports.append(report)
                }
            }

            if let records, let recordsMarker {
                if workspace.legacyImports.contains(recordsMarker) {
                    reports.append(LegacyImportReport(source: "records.json", alreadyImported: true))
                } else {
                    let report = try merge(records, into: &workspace)
                    workspace.legacyImports.append(recordsMarker)
                    reports.append(report)
                }
            }
        }
        return reports
    }

    private func decodeImports(_ data: Data) throws -> LegacyImports {
        let root = try JSONDecoder().decode([String: LegacyJSONValue].self, from: data)
        let allowed = Set(["schema", "python", "articles", "images", "files", "note"])
        if let unsupported = root.keys.first(where: { !allowed.contains($0) }) {
            throw LegacyImporterError.unsupportedImportsField(unsupported)
        }
        try validateImportsShape(root)
        return try JSONDecoder().decode(LegacyImports.self, from: data)
    }

    private func validateImportsShape(_ root: [String: LegacyJSONValue]) throws {
        let articleKeys = Set([
            "id", "revision", "contentHash", "title", "publishedAt", "dateKind", "valueType", "themes",
            "learning", "body", "whyWorth", "value", "boundary", "sources", "visualReferences", "localImages",
            "localFile", "editorialStatus", "editorialReason", "catalogStatus",
        ])
        try validateObjects(root["articles"], at: "articles", allowed: articleKeys) { article, path in
            try validateObject(
                article["learning"], at: "\(path).learning", allowed: ["question", "mechanisms"])
            try validateObjects(
                article["sources"], at: "\(path).sources",
                allowed: ["id", "title", "publisher", "url", "note"])
            try validateObjects(
                article["visualReferences"], at: "\(path).visualReferences",
                allowed: [
                    "label", "observation", "url", "sourcePageUrl", "asset", "sha256", "displayRights",
                    "observedAt",
                ])
            try validateObjects(
                article["localImages"], at: "\(path).localImages", allowed: ["label", "url", "size"])
            try validateObject(
                article["localFile"], at: "\(path).localFile", allowed: ["name", "path", "bytes", "sha256"])
        }
        try validateObjects(root["images"], at: "images", allowed: ["id", "archive", "member", "size"])
        try validateObjects(root["files"], at: "files", allowed: ["id", "path", "sha256", "bytes"])
    }

    private func validateObjects(
        _ value: LegacyJSONValue?, at path: String, allowed: Set<String>,
        nested: (([String: LegacyJSONValue], String) throws -> Void)? = nil
    ) throws {
        guard case .array(let items)? = value else { return }
        for (index, item) in items.enumerated() {
            guard case .object(let object) = item else { continue }
            let itemPath = "\(path)[\(index)]"
            try validateKeys(object, at: itemPath, allowed: allowed)
            try nested?(object, itemPath)
        }
    }

    private func validateObject(_ value: LegacyJSONValue?, at path: String, allowed: Set<String>) throws {
        guard case .object(let object)? = value else { return }
        try validateKeys(object, at: path, allowed: allowed)
    }

    private func validateKeys(_ object: [String: LegacyJSONValue], at path: String, allowed: Set<String>)
        throws
    {
        if let key = object.keys.first(where: { !allowed.contains($0) }) {
            throw LegacyImporterError.unsupportedImportsField("\(path).\(key)")
        }
    }

    private func decodeRecords(_ data: Data) throws -> LegacyRecords {
        let root = try JSONDecoder().decode([String: LegacyJSONValue].self, from: data)
        let readIds: [String]
        if let raw = root["readIds"] {
            let encoded = try JSONEncoder().encode(raw)
            readIds = try JSONDecoder().decode([String].self, from: encoded)
        } else {
            readIds = []
        }
        let groups = root.keys.sorted().map { key -> LegacyRecordGroup in
            switch root[key]! {
            case .array(let items): return LegacyRecordGroup(id: key, items: items, sourceWasArray: true)
            case let value: return LegacyRecordGroup(id: key, items: [value], sourceWasArray: false)
            }
        }
        return LegacyRecords(readIds: readIds, groups: groups)
    }

    private func merge(_ imports: LegacyImports, into workspace: inout PrivateWorkspace) throws
        -> LegacyImportReport
    {
        var articleCount = 0
        var imageCount = 0
        var fileCount = 0

        for image in imports.images {
            let mapped = OriginalImage(
                id: image.id, archive: image.archive, member: image.member, bytes: image.size)
            if try mergeLegacyImage(mapped, into: &workspace.originals.images) { imageCount += 1 }
        }
        for file in imports.files {
            // The article can supply a display name absent from the top-level file entry.
            let knownName = workspace.originals.files.first { $0.id == file.id }?.name
            let mapped = OriginalFile(
                id: file.id, path: file.path, sha256: file.sha256,
                bytes: file.bytes, name: knownName)
            if try appendUnique(mapped, to: &workspace.originals.files, collection: "files") {
                fileCount += 1
            }
        }

        for legacy in imports.articles {
            var imageIDs: [String] = []
            for localImage in legacy.localImages {
                let id = try imageID(fromLegacyRoute: localImage.url, articleID: legacy.id)
                guard let index = workspace.originals.images.firstIndex(where: { $0.id == id }) else {
                    throw LegacyImporterError.missingImageReference(articleID: legacy.id, imageID: id)
                }
                if let file = legacy.localFile,
                    workspace.originals.images[index].archive != file.path
                {
                    throw LegacyImporterError.mismatchedImageArchive(articleID: legacy.id, imageID: id)
                }
                if let localSize = localImage.size,
                    let indexedSize = workspace.originals.images[index].bytes,
                    localSize != indexedSize
                {
                    throw LegacyImporterError.mismatchedImageReference(articleID: legacy.id, imageID: id)
                }
                if let existingLabel = workspace.originals.images[index].label,
                    existingLabel != localImage.label
                {
                    throw LegacyImporterError.conflictingID(collection: "imageLabels", id: id)
                }
                workspace.originals.images[index].label = localImage.label
                imageIDs.append(id)
            }

            var localFileID: String?
            if let file = legacy.localFile {
                guard let fileIndex = workspace.originals.files.firstIndex(where: { $0.id == legacy.id })
                else {
                    throw LegacyImporterError.missingFileReference(articleID: legacy.id)
                }
                let canonicalFile = workspace.originals.files[fileIndex]
                guard canonicalFile.path == file.path,
                    canonicalFile.sha256 == file.sha256,
                    canonicalFile.bytes == file.bytes
                else {
                    throw LegacyImporterError.mismatchedFileReference(articleID: legacy.id)
                }
                if let existingName = canonicalFile.name, existingName != file.name {
                    throw LegacyImporterError.mismatchedFileReference(articleID: legacy.id)
                }
                workspace.originals.files[fileIndex].name = file.name
                localFileID = canonicalFile.id
            }

            let mapped = OriginalArticle(
                id: legacy.id,
                title: legacy.title,
                body: legacy.body,
                localFileId: localFileID,
                imageIds: imageIDs,
                revision: legacy.revision,
                contentHash: legacy.contentHash,
                publishedAt: legacy.publishedAt,
                dateKind: legacy.dateKind,
                valueType: legacy.valueType,
                themes: legacy.themes,
                learning: legacy.learning,
                whyWorth: legacy.whyWorth,
                value: legacy.value,
                boundary: legacy.boundary,
                sources: legacy.sources,
                visualReferences: legacy.visualReferences,
                editorialStatus: legacy.editorialStatus,
                editorialReason: legacy.editorialReason,
                catalogStatus: legacy.catalogStatus
            )
            if try appendUnique(mapped, to: &workspace.originals.articles, collection: "articles") {
                articleCount += 1
            }
        }

        return LegacyImportReport(
            source: "imports.json", importedArticleCount: articleCount, importedImageCount: imageCount,
            importedFileCount: fileCount)
    }

    private func merge(_ records: LegacyRecords, into workspace: inout PrivateWorkspace) throws
        -> LegacyImportReport
    {
        let originalReadIdCount = workspace.readIds.count
        var knownReadIds = Set(workspace.readIds)
        for id in records.readIds where knownReadIds.insert(id).inserted {
            workspace.readIds.append(id)
        }
        for group in records.groups {
            if let existing = workspace.legacyRecords.first(where: { $0.id == group.id }) {
                guard existing == group else { throw LegacyImporterError.conflictingRecordGroup(group.id) }
            } else {
                workspace.legacyRecords.append(group)
            }
        }
        let mappedRecordCount = try mapRecognizedRecords(records.groups, into: &workspace)
        return LegacyImportReport(
            source: "records.json",
            importedReadIdCount: workspace.readIds.count - originalReadIdCount,
            mappedRecordCount: mappedRecordCount,
            archivedRecordGroupCount: records.groups.count
        )
    }

    private func mapRecognizedRecords(_ groups: [LegacyRecordGroup], into workspace: inout PrivateWorkspace)
        throws -> Int
    {
        var mapped = 0
        for group in groups {
            for item in group.items {
                guard case .object(let object) = item else { continue }
                switch group.id {
                case "notes" where object["asset"] != nil:
                    if let value = try? decode(FigureNote.self, from: item),
                        try appendUnique(value, to: &workspace.figureNotes, collection: "figureNotes")
                    {
                        mapped += 1
                    }
                case "notes" where object["quote"] != nil:
                    if let value = try? decode(TextHighlight.self, from: item),
                        try appendUnique(value, to: &workspace.textHighlights, collection: "textHighlights")
                    {
                        mapped += 1
                    }
                case "topics":
                    if let value = try? decode(Topic.self, from: item),
                        try appendUnique(value, to: &workspace.topics, collection: "topics")
                    {
                        mapped += 1
                    }
                case "candidates":
                    if let value = try? decode(ObsidianCandidate.self, from: item),
                        try appendUnique(
                            value, to: &workspace.obsidianCandidates, collection: "obsidianCandidates")
                    {
                        mapped += 1
                    }
                default:
                    continue
                }
            }
        }
        return mapped
    }

    private func decode<T: Decodable>(_ type: T.Type, from value: LegacyJSONValue) throws -> T {
        try JSONDecoder().decode(type, from: JSONEncoder().encode(value))
    }

    private func appendUnique<T: Identifiable & Equatable>(
        _ value: T, to values: inout [T], collection: String
    ) throws -> Bool where T.ID == String {
        guard let existing = values.first(where: { $0.id == value.id }) else {
            values.append(value)
            return true
        }
        guard existing == value else {
            throw LegacyImporterError.conflictingID(collection: collection, id: value.id)
        }
        return false
    }

    private func mergeLegacyImage(_ value: OriginalImage, into values: inout [OriginalImage]) throws -> Bool {
        guard let existing = values.first(where: { $0.id == value.id }) else {
            values.append(value)
            return true
        }
        guard existing.archive == value.archive,
            existing.member == value.member,
            existing.bytes == value.bytes,
            existing.url == nil
        else {
            throw LegacyImporterError.conflictingID(collection: "images", id: value.id)
        }
        return false
    }

    private func imageID(fromLegacyRoute route: String, articleID: String) throws -> String {
        guard let components = URLComponents(string: route),
            let last = components.path.split(separator: "/").last,
            !last.isEmpty
        else {
            throw LegacyImporterError.missingImageReference(articleID: articleID, imageID: "")
        }
        return String(last)
    }

    private func fingerprint(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

private struct LegacyImports: Decodable {
    var articles: [LegacyArticle]
    var images: [LegacyImage]
    var files: [LegacyFile]
}

private struct LegacyArticle: Decodable {
    var id: String
    var revision: String?
    var contentHash: String?
    var title: String
    var publishedAt: String?
    var dateKind: String?
    var valueType: String?
    var themes: [String]
    var learning: OriginalLearning?
    var body: [String]
    var whyWorth: String?
    var value: String?
    var boundary: String?
    var sources: [ResearchSource]
    var visualReferences: [VisualReference]
    var localImages: [LegacyLocalImage]
    var localFile: LegacyLocalFile?
    var editorialStatus: String?
    var editorialReason: String?
    var catalogStatus: String?
}

private struct LegacyLocalImage: Decodable {
    var label: String?
    var url: String
    var size: Int?
}
private struct LegacyLocalFile: Decodable {
    var name: String?
    var path: String
    var bytes: Int?
    var sha256: String?
}
private struct LegacyImage: Decodable {
    var id: String
    var archive: String
    var member: String
    var size: Int?
}
private struct LegacyFile: Decodable {
    var id: String
    var path: String
    var sha256: String?
    var bytes: Int?
}
private struct LegacyRecords {
    var readIds: [String]
    var groups: [LegacyRecordGroup]
}
