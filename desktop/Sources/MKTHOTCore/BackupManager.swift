import Foundation

public struct BackupConflict: Codable, Sendable, Equatable {
    public var collection: String
    public var id: String

    public var differences: [String]?

    public init(collection: String, id: String, differences: [String]? = nil) {
        self.differences = differences
        self.collection = collection
        self.id = id
    }
}

public struct BackupDanglingLink: Codable, Sendable, Equatable {
    public var owner: String
    public var reference: String

    public init(owner: String, reference: String) {
        self.owner = owner
        self.reference = reference
    }
}

public struct BackupRestoreReport: Codable, Sendable, Equatable {
    public var importedCounts: [String: Int]
    public var conflicts: [BackupConflict]
    public var danglingLinks: [BackupDanglingLink]

    public init(
        importedCounts: [String: Int] = [:],
        conflicts: [BackupConflict] = [],
        danglingLinks: [BackupDanglingLink] = []
    ) {
        self.importedCounts = importedCounts
        self.conflicts = conflicts
        self.danglingLinks = danglingLinks
    }
}

public struct BackupRestorePreview: Sendable {
    public let report: BackupRestoreReport
    fileprivate let before: PrivateWorkspace
    fileprivate let merged: PrivateWorkspace
}

public enum BackupManager {
    public static func export(from store: PrivateWorkspaceStore, to url: URL) throws {
        try export(store.read(), to: url)
    }

    public static func export(_ workspace: PrivateWorkspace, to url: URL) throws {
        try workspace.validate()
        try AtomicJSONStore.write(workspace, to: url)
    }

    /// Imports only missing records. Same-ID records with different values are reported and retained locally.
    @discardableResult
    public static func restore(
        from url: URL,
        into store: PrivateWorkspaceStore
    ) throws -> BackupRestoreReport {
        try restore(preview(from: url, into: store), into: store)
    }

    public static func preview(from url: URL, into store: PrivateWorkspaceStore) throws -> BackupRestorePreview {
        let incoming = try AtomicJSONStore.read(PrivateWorkspace.self, from: url)
        try incoming.validate()
        let before = try store.read()
        var current = before
        var report = BackupRestoreReport()
        try mergeOptional(
            &current.lastSession,
            incoming.lastSession,
            collection: "lastSession",
            conflicts: &report.conflicts,
            importedCounts: &report.importedCounts
        )
        try merge(
            &current.figureNotes, incoming.figureNotes, collection: "figureNotes",
            conflicts: &report.conflicts, counts: &report.importedCounts)
        try merge(
            &current.textHighlights, incoming.textHighlights, collection: "textHighlights",
            conflicts: &report.conflicts, counts: &report.importedCounts)
        try merge(
            &current.brainstorms, incoming.brainstorms, collection: "brainstorms",
            conflicts: &report.conflicts, counts: &report.importedCounts)
        try merge(
            &current.topics, incoming.topics, collection: "topics", conflicts: &report.conflicts,
            counts: &report.importedCounts)
        try merge(
            &current.agentRounds, incoming.agentRounds, collection: "agentRounds",
            conflicts: &report.conflicts, counts: &report.importedCounts)
        try merge(
            &current.obsidianCandidates, incoming.obsidianCandidates, collection: "obsidianCandidates",
            conflicts: &report.conflicts, counts: &report.importedCounts)
        try mergeCollected(
            &current.collectedItems, incoming.collectedItems, conflicts: &report.conflicts,
            counts: &report.importedCounts)
        try merge(
            &current.catalog, incoming.catalog, collection: "catalog", conflicts: &report.conflicts,
            counts: &report.importedCounts, id: \ResearchCase.id)
        try merge(
            &current.snapshots, incoming.snapshots, collection: "snapshots", conflicts: &report.conflicts,
            counts: &report.importedCounts)
        try merge(
            &current.originals.articles, incoming.originals.articles, collection: "originals.articles",
            conflicts: &report.conflicts, counts: &report.importedCounts)
        try merge(
            &current.originals.images, incoming.originals.images, collection: "originals.images",
            conflicts: &report.conflicts, counts: &report.importedCounts)
        try merge(
            &current.originals.files, incoming.originals.files, collection: "originals.files",
            conflicts: &report.conflicts, counts: &report.importedCounts)
        try merge(
            &current.originals.captures, incoming.originals.captures, collection: "originals.captures",
            conflicts: &report.conflicts, counts: &report.importedCounts)
        try merge(
            &current.originals.videos, incoming.originals.videos, collection: "originals.videos",
            conflicts: &report.conflicts, counts: &report.importedCounts)
        try merge(
            &current.legacyRecords, incoming.legacyRecords, collection: "legacyRecords",
            conflicts: &report.conflicts, counts: &report.importedCounts, id: \LegacyRecordGroup.id)
        union(&current.readIds, incoming.readIds, key: "readIds", counts: &report.importedCounts)
        union(
            &current.legacyImports, incoming.legacyImports, key: "legacyImports",
            counts: &report.importedCounts)
        report.danglingLinks = danglingLinks(in: current)
        try current.validate()
        return BackupRestorePreview(report: report, before: before, merged: current)
    }

    @discardableResult
    public static func restore(_ preview: BackupRestorePreview, into store: PrivateWorkspaceStore) throws -> BackupRestoreReport {
        try store.transaction { current in
            guard current == preview.before else {
                throw ContractError.invalid("预览后本机记录已变化，请重新选择备份并核对差异。")
            }
            current = preview.merged
        }
        return preview.report
    }

    private static func merge<Item: Identifiable & Equatable & Encodable>(
        _ current: inout [Item],
        _ incoming: [Item],
        collection: String,
        conflicts: inout [BackupConflict],
        counts: inout [String: Int]
    ) throws where Item.ID == String {
        try merge(
            &current, incoming, collection: collection, conflicts: &conflicts, counts: &counts, id: \Item.id)
    }

    private static func merge<Item: Equatable & Encodable>(
        _ current: inout [Item],
        _ incoming: [Item],
        collection: String,
        conflicts: inout [BackupConflict],
        counts: inout [String: Int],
        id: KeyPath<Item, String>
    ) throws {
        for candidate in incoming {
            let candidateId = candidate[keyPath: id]
            guard let existing = current.first(where: { $0[keyPath: id] == candidateId }) else {
                current.append(candidate)
                counts[collection, default: 0] += 1
                continue
            }
            if existing != candidate {
                conflicts.append(try conflict(collection, candidateId, local: existing, incoming: candidate))
            }
        }
    }

    private static func mergeCollected(
        _ current: inout [CollectedItem],
        _ incoming: [CollectedItem],
        conflicts: inout [BackupConflict],
        counts: inout [String: Int]
    ) throws {
        try merge(
            &current, incoming, collection: "collectedItems", conflicts: &conflicts, counts: &counts,
            id: \CollectedItem.itemId)
    }

    private static func mergeOptional<Item: Equatable & Encodable>(
        _ current: inout Item?,
        _ incoming: Item?,
        collection: String,
        conflicts: inout [BackupConflict],
        importedCounts: inout [String: Int]
    ) throws {
        guard let incoming else { return }
        guard let currentValue = current else {
            current = incoming
            importedCounts[collection, default: 0] += 1
            return
        }
        if currentValue != incoming {
            conflicts.append(try conflict(collection, "singleton", local: currentValue, incoming: incoming))
        }
    }

    private static func conflict<T: Encodable>(_ collection: String, _ id: String, local: T, incoming: T) throws -> BackupConflict {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        func fields(_ item: T) throws -> [String: LegacyJSONValue] {
            try JSONDecoder().decode([String: LegacyJSONValue].self, from: encoder.encode(item))
        }
        func display(_ value: LegacyJSONValue?) throws -> String {
            guard let value else { return "（无此字段）" }
            if case .string(let text) = value { return text }
            return String(decoding: try encoder.encode(value), as: UTF8.self)
        }
        let left = try fields(local), right = try fields(incoming)
        let changed = Set(left.keys).union(right.keys).filter { left[$0] != right[$0] }.sorted()
        return BackupConflict(collection: collection, id: id, differences: try changed.map { key in
            "\(key)\n本机　\(try display(left[key]))\n备份　\(try display(right[key]))"
        })
    }

    private static func union(
        _ current: inout [String],
        _ incoming: [String],
        key: String,
        counts: inout [String: Int]
    ) {
        var known = Set(current)
        for value in incoming where known.insert(value).inserted {
            current.append(value)
            counts[key, default: 0] += 1
        }
    }

    private static func danglingLinks(in workspace: PrivateWorkspace) -> [BackupDanglingLink] {
        var issues: [BackupDanglingLink] = []
        let caseIds = Set(workspace.catalog.map(\.id) + workspace.snapshots.map { $0.record.id })
        let collectedIds = Set(workspace.collectedItems.map(\.itemId))
        let originalArticleIds = Set(workspace.originals.articles.map(\.id))
        let originalFileIds = Set(workspace.originals.files.map(\.id))
        let originalImageIds = Set(workspace.originals.images.map(\.id))
        let caseVersions = workspace.catalog + workspace.snapshots.map(\.record)
        let anchoredCases = caseVersions.compactMap { record -> (ResearchCase, String)? in
            guard let revision = try? record.anchorRevision() else { return nil }
            return (record, revision)
        }
        let captureIds = Set(workspace.originals.captures.map(\.id))
        let videoIds = Set(workspace.originals.videos.map(\.id))

        func versionKey(caseId: String, revision: String?, asset: String) -> String {
            "\(caseId)\u{1f}\(revision ?? "")\u{1f}\(asset)"
        }
        let versionedAssets = Set(
            anchoredCases.flatMap { record, revision in
                record.visualReferences.map {
                    versionKey(caseId: record.id, revision: revision, asset: $0.asset)
                }
            })
        let unversionedAssetsByCase = Set(
            caseVersions.flatMap { record in
                record.visualReferences.map { "\(record.id)\u{1f}\($0.asset)" }
            })

        func checkCase(_ id: String, owner: String) {
            if !caseIds.contains(id) { issues.append(.init(owner: owner, reference: "case:\(id)")) }
        }
        func checkAsset(_ asset: String, caseId: String, revision: String?, owner: String) {
            let found =
                revision.map {
                    versionedAssets.contains(versionKey(caseId: caseId, revision: $0, asset: asset))
                } ?? unversionedAssetsByCase.contains("\(caseId)\u{1f}\(asset)")
            if !found {
                issues.append(
                    .init(owner: owner, reference: "asset:\(caseId):\(revision ?? "unknown"):\(asset)"))
            }
        }
        func anchoredCase(caseId: String, revision: String) -> ResearchCase? {
            anchoredCases.first { $0.0.id == caseId && $0.1 == revision }?.0
        }
        func checkTextAnchor(
            caseId: String, revision: String, sectionIndex: Int, paragraphIndex: Int?,
            quote: String? = nil, occurrence: Int? = nil, owner: String
        ) {
            guard let record = anchoredCase(caseId: caseId, revision: revision),
                record.sections.indices.contains(sectionIndex)
            else {
                issues.append(
                    .init(
                        owner: owner,
                        reference: "textAnchor:\(sectionIndex):\(paragraphIndex ?? occurrence ?? 0)"))
                return
            }
            if let paragraphIndex, !record.sections[sectionIndex].paragraphs.indices.contains(paragraphIndex)
            {
                issues.append(.init(owner: owner, reference: "textAnchor:\(sectionIndex):\(paragraphIndex)"))
            }
            if let quote, let occurrence {
                let text = record.sections[sectionIndex].paragraphs.joined(separator: "\n")
                if occurrenceCount(of: quote, in: text) <= occurrence {
                    issues.append(.init(owner: owner, reference: "textAnchor:\(sectionIndex):\(occurrence)"))
                }
            }
        }

        if let session = workspace.lastSession {
            checkCase(session.caseId, owner: "lastSession")
            if let sectionIndex = session.sectionIndex {
                checkTextAnchor(
                    caseId: session.caseId, revision: session.caseRevision,
                    sectionIndex: sectionIndex, paragraphIndex: session.paragraphIndex, owner: "lastSession"
                )
            } else if session.paragraphIndex != nil
                || anchoredCase(caseId: session.caseId, revision: session.caseRevision) == nil
            {
                issues.append(
                    .init(
                        owner: "lastSession",
                        reference: "caseRevision:\(session.caseId):\(session.caseRevision)"))
            }
            if let asset = session.asset {
                checkAsset(
                    asset, caseId: session.caseId, revision: session.caseRevision, owner: "lastSession")
            }
        }
        for note in workspace.figureNotes {
            checkCase(note.caseId, owner: "figureNote:\(note.id)")
            checkAsset(
                note.asset, caseId: note.caseId, revision: note.caseRevision, owner: "figureNote:\(note.id)")
        }
        for highlight in workspace.textHighlights {
            checkCase(highlight.caseId, owner: "textHighlight:\(highlight.id)")
            checkTextAnchor(
                caseId: highlight.caseId, revision: highlight.caseRevision,
                sectionIndex: highlight.sectionIndex, paragraphIndex: nil,
                quote: highlight.quote, occurrence: highlight.occurrence,
                owner: "textHighlight:\(highlight.id)"
            )
            if let asset = highlight.linkedAsset {
                checkAsset(
                    asset, caseId: highlight.caseId, revision: highlight.caseRevision,
                    owner: "textHighlight:\(highlight.id)")
            }
        }
        for brainstorm in workspace.brainstorms {
            brainstorm.caseIds.forEach { checkCase($0, owner: "brainstorm:\(brainstorm.id)") }
            for asset in brainstorm.assets {
                let found =
                    brainstorm.caseIds.contains { unversionedAssetsByCase.contains("\($0)\u{1f}\(asset)") }
                    || originalImageIds.contains(asset) || captureIds.contains(asset)
                    || videoIds.contains(asset)
                if !found {
                    issues.append(.init(owner: "brainstorm:\(brainstorm.id)", reference: "asset:\(asset)"))
                }
            }
            for itemId in brainstorm.collectedItemIds where !collectedIds.contains(itemId) {
                issues.append(
                    .init(owner: "brainstorm:\(brainstorm.id)", reference: "collectedItem:\(itemId)"))
            }
        }
        for topic in workspace.topics {
            topic.caseIds.forEach { checkCase($0, owner: "topic:\(topic.id)") }
            for pair in topic.pairs {
                checkCase(pair.a, owner: "topic:\(topic.id)")
                checkCase(pair.b, owner: "topic:\(topic.id)")
                if let asset = pair.aAsset {
                    checkAsset(asset, caseId: pair.a, revision: nil, owner: "topic:\(topic.id)")
                }
                if let asset = pair.bAsset {
                    checkAsset(asset, caseId: pair.b, revision: nil, owner: "topic:\(topic.id)")
                }
            }
        }
        for candidate in workspace.obsidianCandidates {
            candidate.caseIds.forEach { checkCase($0, owner: "obsidianCandidate:\(candidate.id)") }
        }
        for item in workspace.collectedItems {
            checkCase(item.caseId, owner: "collectedItem:\(item.itemId)")
            if let figureNumber = item.figureNumber,
                let record = workspace.catalog.first(where: { $0.id == item.caseId })
                    ?? workspace.snapshots.last(where: { $0.record.id == item.caseId })?.record,
                (figureNumber < 1 || figureNumber > record.visualReferences.count)
            {
                issues.append(
                    .init(
                        owner: "collectedItem:\(item.itemId)",
                        reference: "figureNumber:\(item.caseId):\(figureNumber)"))
            }
            if let asset = item.asset {
                checkAsset(asset, caseId: item.caseId, revision: nil, owner: "collectedItem:\(item.itemId)")
            }
        }
        for article in workspace.originals.articles {
            if let fileId = article.localFileId, !originalFileIds.contains(fileId) {
                issues.append(.init(owner: "originalArticle:\(article.id)", reference: "file:\(fileId)"))
            }
            for imageId in article.imageIds where !originalImageIds.contains(imageId) {
                issues.append(.init(owner: "originalArticle:\(article.id)", reference: "image:\(imageId)"))
            }
        }
        for file in workspace.originals.files where !FileManager.default.fileExists(atPath: file.path) {
            issues.append(.init(owner: "originalFile:\(file.id)", reference: "localPath:\(file.path)"))
        }
        for capture in workspace.originals.captures
        where !FileManager.default.fileExists(atPath: capture.path) {
            issues.append(
                .init(owner: "originalCapture:\(capture.id)", reference: "localPath:\(capture.path)"))
        }
        for image in workspace.originals.images {
            if let archive = image.archive, !FileManager.default.fileExists(atPath: archive) {
                issues.append(.init(owner: "originalImage:\(image.id)", reference: "localPath:\(archive)"))
            }
        }
        for video in workspace.originals.videos {
            guard let cover = video.cover, URL(string: cover)?.scheme == nil,
                !FileManager.default.fileExists(atPath: cover)
            else { continue }
            issues.append(.init(owner: "externalVideo:\(video.id)", reference: "localPath:\(cover)"))
        }
        for readId in workspace.readIds {
            if let mobileItemID = mobileItemID(from: readId) {
                if !collectedIds.contains(mobileItemID) {
                    issues.append(.init(owner: "readIds", reference: "collectedItem:\(mobileItemID)"))
                }
            } else if !caseIds.contains(readId) && !originalArticleIds.contains(readId) {
                issues.append(.init(owner: "readIds", reference: "record:\(readId)"))
            }
        }
        return issues
    }

    /// Mobile read markers are length framed because item IDs may themselves contain `/`.
    private static func mobileItemID(from readID: String) -> String? {
        let prefix = "mobile/"
        guard readID.hasPrefix(prefix) else { return nil }
        let suffix = readID.dropFirst(prefix.count)
        guard let colon = suffix.firstIndex(of: ":"),
            let byteCount = Int(suffix[..<colon]), byteCount > 0, byteCount < suffix.utf8.count
        else { return nil }
        let framed = suffix[suffix.index(after: colon)...]
        guard let itemEnd = framed.utf8.index(
                framed.utf8.startIndex, offsetBy: byteCount, limitedBy: framed.utf8.endIndex),
            itemEnd < framed.utf8.endIndex,
            framed.utf8[itemEnd] == 47,
            (try? WorkbenchTime.instant(String(framed[framed.index(after: itemEnd)...]))) != nil
        else { return nil }
        return String(decoding: framed.utf8[..<itemEnd], as: UTF8.self)
    }

    private static func occurrenceCount(of quote: String, in text: String) -> Int {
        guard !quote.isEmpty else { return 0 }
        var count = 0
        var remainder = text[...]
        while let range = remainder.range(of: quote) {
            count += 1
            remainder = remainder[range.upperBound...]
        }
        return count
    }
}
