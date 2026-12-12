import Foundation

public enum MobileKind: String, Codable, Sendable {
    case note
    case deepDive = "deep-dive"
    case both
}

public enum ReviewStatus: String, Codable, Sendable {
    case adopted, pending, rejected
}

public enum SnapshotReason: String, Codable, Sendable {
    case revised, removed
}

public struct Pin: Codable, Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct LastSession: Codable, Sendable, Equatable {
    public var caseId: String
    public var caseRevision: String
    public var asset: String?
    public var figureNumber: Int?
    public var sectionIndex: Int?
    public var paragraphIndex: Int?
    public var scrollAnchor: String?
    public var draft: String?

    public init(
        caseId: String,
        caseRevision: String,
        asset: String? = nil,
        figureNumber: Int? = nil,
        sectionIndex: Int? = nil,
        paragraphIndex: Int? = nil,
        scrollAnchor: String? = nil,
        draft: String? = nil
    ) {
        self.caseId = caseId
        self.caseRevision = caseRevision
        self.asset = asset
        self.figureNumber = figureNumber
        self.sectionIndex = sectionIndex
        self.paragraphIndex = paragraphIndex
        self.scrollAnchor = scrollAnchor
        self.draft = draft
    }
}

public struct NoteEdit: Codable, Sendable, Equatable {
    public var text: String
    public var withdrawn: Bool
    public var updatedAt: String
    public var pin: Pin?
    public var linkedAsset: String?

    public init(
        text: String,
        withdrawn: Bool,
        updatedAt: String,
        pin: Pin? = nil,
        linkedAsset: String? = nil
    ) {
        self.text = text
        self.withdrawn = withdrawn
        self.updatedAt = updatedAt
        self.pin = pin
        self.linkedAsset = linkedAsset
    }
}

public struct FigureNote: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var caseId: String
    public var caseRevision: String
    public var asset: String
    public var pin: Pin?
    public var text: String
    public var editHistory: [NoteEdit]
    public var withdrawn: Bool
    public var updatedAt: String

    public init(
        id: String,
        caseId: String,
        caseRevision: String,
        asset: String,
        pin: Pin? = nil,
        text: String,
        editHistory: [NoteEdit] = [],
        withdrawn: Bool = false,
        updatedAt: String
    ) {
        self.id = id
        self.caseId = caseId
        self.caseRevision = caseRevision
        self.asset = asset
        self.pin = pin
        self.text = text
        self.editHistory = editHistory
        self.withdrawn = withdrawn
        self.updatedAt = updatedAt
    }
}

public struct TextHighlight: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var caseId: String
    public var caseRevision: String
    public var sectionIndex: Int
    public var quote: String
    public var occurrence: Int
    public var comment: String
    public var linkedAsset: String?
    public var editHistory: [NoteEdit]
    public var withdrawn: Bool
    public var updatedAt: String

    public init(
        id: String,
        caseId: String,
        caseRevision: String,
        sectionIndex: Int,
        quote: String,
        occurrence: Int,
        comment: String,
        linkedAsset: String? = nil,
        editHistory: [NoteEdit] = [],
        withdrawn: Bool = false,
        updatedAt: String
    ) {
        self.id = id
        self.caseId = caseId
        self.caseRevision = caseRevision
        self.sectionIndex = sectionIndex
        self.quote = quote
        self.occurrence = occurrence
        self.comment = comment
        self.linkedAsset = linkedAsset
        self.editHistory = editHistory
        self.withdrawn = withdrawn
        self.updatedAt = updatedAt
    }
}

public struct BrainstormEdit: Codable, Sendable, Equatable {
    public var title: String
    public var bodyMarkdown: String
    public var withdrawn: Bool
    public var updatedAt: String

    public init(title: String, bodyMarkdown: String, withdrawn: Bool, updatedAt: String) {
        self.title = title
        self.bodyMarkdown = bodyMarkdown
        self.withdrawn = withdrawn
        self.updatedAt = updatedAt
    }
}

public struct Brainstorm: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var bodyMarkdown: String
    public var caseIds: [String]
    public var assets: [String]
    public var collectedItemIds: [String]
    public var editHistory: [BrainstormEdit]
    public var withdrawn: Bool
    public var updatedAt: String

    public init(
        id: String,
        title: String,
        bodyMarkdown: String,
        caseIds: [String] = [],
        assets: [String] = [],
        collectedItemIds: [String] = [],
        editHistory: [BrainstormEdit] = [],
        withdrawn: Bool = false,
        updatedAt: String
    ) {
        self.id = id
        self.title = title
        self.bodyMarkdown = bodyMarkdown
        self.caseIds = caseIds
        self.assets = assets
        self.collectedItemIds = collectedItemIds
        self.editHistory = editHistory
        self.withdrawn = withdrawn
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, bodyMarkdown, caseIds, assets, collectedItemIds
        case editHistory, withdrawn, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        bodyMarkdown = try container.decode(String.self, forKey: .bodyMarkdown)
        caseIds = try container.decodeIfPresent([String].self, forKey: .caseIds) ?? []
        assets = try container.decodeIfPresent([String].self, forKey: .assets) ?? []
        collectedItemIds = try container.decodeIfPresent([String].self, forKey: .collectedItemIds) ?? []
        editHistory = try container.decodeIfPresent([BrainstormEdit].self, forKey: .editHistory) ?? []
        withdrawn = try container.decodeIfPresent(Bool.self, forKey: .withdrawn) ?? false
        updatedAt = try container.decode(String.self, forKey: .updatedAt)
    }
}

public struct TopicPair: Codable, Sendable, Equatable {
    public var a: String
    public var b: String
    public var aAsset: String?
    public var bAsset: String?
    public var judgment: String

    public init(
        a: String,
        b: String,
        aAsset: String? = nil,
        bAsset: String? = nil,
        judgment: String
    ) {
        self.a = a
        self.b = b
        self.aAsset = aAsset
        self.bAsset = bAsset
        self.judgment = judgment
    }
}

public struct Topic: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var question: String
    public var caseIds: [String]
    public var pairs: [TopicPair]
    public var brainstormMarkdown: String
    public var updatedAt: String

    public init(
        id: String,
        title: String,
        question: String,
        caseIds: [String] = [],
        pairs: [TopicPair] = [],
        brainstormMarkdown: String,
        updatedAt: String
    ) {
        self.id = id
        self.title = title
        self.question = question
        self.caseIds = caseIds
        self.pairs = pairs
        self.brainstormMarkdown = brainstormMarkdown
        self.updatedAt = updatedAt
    }
}

public struct AgentResult: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var text: String
    public var status: ReviewStatus

    public init(id: String, text: String, status: ReviewStatus = .pending) {
        self.id = id
        self.text = text
        self.status = status
    }
}

public struct AgentRound: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var ownerCaseId: String?
    public var ownerTopicId: String?
    public var sourceCaseIds: [String]?
    public var exportedMarkdown: String
    public var results: [AgentResult]
    public var updatedAt: String

    public init(
        id: String,
        title: String,
        ownerCaseId: String? = nil,
        ownerTopicId: String? = nil,
        sourceCaseIds: [String]? = nil,
        exportedMarkdown: String,
        results: [AgentResult] = [],
        updatedAt: String
    ) {
        self.id = id
        self.title = title
        self.ownerCaseId = ownerCaseId
        self.ownerTopicId = ownerTopicId
        self.sourceCaseIds = sourceCaseIds
        self.exportedMarkdown = exportedMarkdown
        self.results = results
        self.updatedAt = updatedAt
    }
}

public struct ObsidianCandidate: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var bodyMarkdown: String
    public var caseIds: [String]
    public var updatedAt: String

    public init(
        id: String, title: String, bodyMarkdown: String, caseIds: [String] = [], updatedAt: String
    ) {
        self.id = id
        self.title = title
        self.bodyMarkdown = bodyMarkdown
        self.caseIds = caseIds
        self.updatedAt = updatedAt
    }
}

public struct MobileItem: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case itemId, caseId, asset, figureNumber, kind, note, updatedAt, withdrawn
    }
    public var itemId: String
    public var caseId: String
    public var asset: String?
    public var figureNumber: Int?
    public var kind: MobileKind
    public var note: String?
    public var updatedAt: String
    public var withdrawn: Bool

    public init(
        itemId: String,
        caseId: String,
        asset: String? = nil,
        figureNumber: Int? = nil,
        kind: MobileKind,
        note: String? = nil,
        updatedAt: String,
        withdrawn: Bool
    ) {
        self.itemId = itemId
        self.caseId = caseId
        self.asset = asset
        self.figureNumber = figureNumber
        self.kind = kind
        self.note = note
        self.updatedAt = updatedAt
        self.withdrawn = withdrawn
    }
}

public struct CollectedItem: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case itemId, caseId, asset, figureNumber, kind, note, updatedAt, withdrawn, editHistory
    }
    public var itemId: String
    public var caseId: String
    public var asset: String?
    public var figureNumber: Int?
    public var kind: MobileKind
    public var note: String?
    public var updatedAt: String
    public var withdrawn: Bool
    public var editHistory: [MobileItem]

    public init(
        itemId: String,
        caseId: String,
        asset: String? = nil,
        figureNumber: Int? = nil,
        kind: MobileKind,
        note: String? = nil,
        updatedAt: String,
        withdrawn: Bool,
        editHistory: [MobileItem] = []
    ) {
        self.itemId = itemId
        self.caseId = caseId
        self.asset = asset
        self.figureNumber = figureNumber
        self.kind = kind
        self.note = note
        self.updatedAt = updatedAt
        self.withdrawn = withdrawn
        self.editHistory = editHistory
    }
}

public struct MobileHandoff: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey, CaseIterable { case schemaVersion, exportedAt, deviceLabel, items }
    public static let version = "mkthot-mobile-handoff-1"
    public static let device = "mobile-web"
    public var schemaVersion: String
    public var exportedAt: String
    public var deviceLabel: String
    public var items: [MobileItem]

    public init(
        schemaVersion: String = MobileHandoff.version,
        exportedAt: String,
        deviceLabel: String = MobileHandoff.device,
        items: [MobileItem] = []
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.deviceLabel = deviceLabel
        self.items = items
    }
}

public struct CaseSnapshot: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var record: ResearchCase
    public var reason: SnapshotReason
    public var capturedAt: String

    public init(id: String, record: ResearchCase, reason: SnapshotReason, capturedAt: String) {
        self.id = id
        self.record = record
        self.reason = reason
        self.capturedAt = capturedAt
    }
}

public struct PrivateWorkspace: Codable, Sendable, Equatable {
    public static let version = "mkthot-private-workspace-1"
    public var schemaVersion: String
    public var originals: OriginalIndex
    public var lastSession: LastSession?
    public var figureNotes: [FigureNote]
    public var textHighlights: [TextHighlight]
    public var brainstorms: [Brainstorm]
    public var topics: [Topic]
    public var agentRounds: [AgentRound]
    public var obsidianCandidates: [ObsidianCandidate]
    public var collectedItems: [CollectedItem]
    public var readIds: [String]
    public var legacyImports: [String]
    public var legacyRecords: [LegacyRecordGroup]
    public var catalog: [ResearchCase]
    public var snapshots: [CaseSnapshot]

    public init(
        schemaVersion: String = PrivateWorkspace.version,
        originals: OriginalIndex = OriginalIndex(),
        lastSession: LastSession? = nil,
        figureNotes: [FigureNote] = [],
        textHighlights: [TextHighlight] = [],
        brainstorms: [Brainstorm] = [],
        topics: [Topic] = [],
        agentRounds: [AgentRound] = [],
        obsidianCandidates: [ObsidianCandidate] = [],
        collectedItems: [CollectedItem] = [],
        readIds: [String] = [],
        legacyImports: [String] = [],
        legacyRecords: [LegacyRecordGroup] = [],
        catalog: [ResearchCase] = [],
        snapshots: [CaseSnapshot] = []
    ) {
        self.schemaVersion = schemaVersion
        self.originals = originals
        self.lastSession = lastSession
        self.figureNotes = figureNotes
        self.textHighlights = textHighlights
        self.brainstorms = brainstorms
        self.topics = topics
        self.agentRounds = agentRounds
        self.obsidianCandidates = obsidianCandidates
        self.collectedItems = collectedItems
        self.readIds = readIds
        self.legacyImports = legacyImports
        self.legacyRecords = legacyRecords
        self.catalog = catalog
        self.snapshots = snapshots
    }
}

public enum ContractError: Error, Equatable, Sendable {
    case invalid(String)
}

/// ISO 8601 with numeric offset or Z. Compare whole seconds and fractional digits
/// separately so two distinct edits inside one millisecond stay ordered.
public enum WorkbenchTime {
    public static func now() -> String {
        Date().formatted(
            .iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(
                separator: .colon))
    }

    struct Instant: Comparable {
        let second: Date
        let nanos: Int
        static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.second, lhs.nanos) < (rhs.second, rhs.nanos)
        }
    }

    static func instant(_ value: String) throws -> Instant {
        let pattern =
            /([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\.([0-9]{1,9}))?(Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])/
        guard let match = value.wholeMatch(of: pattern) else {
            throw ContractError.invalid("timestamp")
        }
        let (_, year, month, day, hour, minute, second, fraction, zone) = match.output
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .gmt
        let components = DateComponents(
            year: Int(year), month: Int(month), day: Int(day),
            hour: Int(hour), minute: Int(minute), second: Int(second))
        guard components.isValidDate(in: calendar), let wallTime = calendar.date(from: components)
        else {
            throw ContractError.invalid("timestamp")
        }
        var offset = 0
        if zone != "Z" {
            let hours = Int(zone.dropFirst().prefix(2)) ?? 0
            let minutes = Int(zone.suffix(2)) ?? 0
            offset = (hours * 60 + minutes) * 60 * (zone.first == "+" ? 1 : -1)
        }
        let nanos = Int((String(fraction ?? "") + "000000000").prefix(9)) ?? 0
        return Instant(second: wallTime.addingTimeInterval(Double(-offset)), nanos: nanos)
    }
}

private func validateIDs(_ ids: [String], _ field: String) throws {
    guard ids.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
        Set(ids).count == ids.count
    else { throw ContractError.invalid(field) }
}

extension Pin {
    fileprivate func validate() throws {
        guard (0...1).contains(x), (0...1).contains(y) else { throw ContractError.invalid("pin") }
    }
}

extension PrivateWorkspace {
    /// Validates the stored shapes. Missing external references remain recoverable
    /// and are reported by BackupManager against the available catalog and files.
    public func validate() throws {
        guard schemaVersion == Self.version,
            originals.schemaVersion == "mkthot-original-index-1"
        else {
            throw ContractError.invalid("schemaVersion")
        }
        try validateIDs(figureNotes.map(\.id), "figureNotes")
        try validateIDs(textHighlights.map(\.id), "textHighlights")
        try validateIDs(brainstorms.map(\.id), "brainstorms")
        try validateIDs(topics.map(\.id), "topics")
        try validateIDs(agentRounds.map(\.id), "agentRounds")
        try validateIDs(obsidianCandidates.map(\.id), "obsidianCandidates")
        try validateIDs(collectedItems.map(\.itemId), "collectedItems")
        try validateIDs(catalog.map(\.id), "catalog")
        try validateIDs(snapshots.map(\.id), "snapshots")
        try validateIDs(legacyRecords.map(\.id), "legacyRecords")
        try validateIDs(readIds, "readIds")
        try validateIDs(legacyImports, "legacyImports")
        try validateIDs(originals.articles.map(\.id), "articles")
        try validateIDs(originals.files.map(\.id), "files")
        try validateIDs(originals.images.map(\.id), "images")
        try validateIDs(originals.captures.map(\.id), "captures")
        try validateIDs(originals.videos.map(\.id), "videos")

        if let session = lastSession {
            try validateAnchor(caseID: session.caseId, revision: session.caseRevision)
            guard (session.figureNumber ?? 1) > 0, (session.sectionIndex ?? 0) >= 0,
                (session.paragraphIndex ?? 0) >= 0
            else { throw ContractError.invalid("lastSession") }
        }
        for note in figureNotes {
            try validateAnchor(caseID: note.caseId, revision: note.caseRevision)
            try validateIDs([note.asset], "figureNotes.asset")
            try note.pin?.validate()
            try validateHistory(note.editHistory)
        }
        for highlight in textHighlights {
            try validateAnchor(caseID: highlight.caseId, revision: highlight.caseRevision)
            guard highlight.sectionIndex >= 0, highlight.occurrence >= 0, !highlight.quote.isEmpty
            else { throw ContractError.invalid("textHighlights.anchor") }
            try validateHistory(highlight.editHistory)
        }
        for brainstorm in brainstorms {
            for edit in brainstorm.editHistory {
                _ = try WorkbenchTime.instant(edit.updatedAt)
            }
        }
        for topic in topics {
            try validateIDs(topic.caseIds, "topics.caseIds")
            let containsSameCaseComparison = topic.pairs.contains { $0.a == $0.b }
            guard (topic.caseIds.count >= 2 || containsSameCaseComparison),
                topic.pairs.allSatisfy({ pair in
                    guard topic.caseIds.contains(pair.a), topic.caseIds.contains(pair.b) else {
                        return false
                    }
                    if pair.a != pair.b {
                        return true
                    }
                    guard let aAsset = pair.aAsset?.trimmingCharacters(in: .whitespacesAndNewlines),
                        let bAsset = pair.bAsset?.trimmingCharacters(in: .whitespacesAndNewlines)
                    else { return false }
                    return !aAsset.isEmpty && !bAsset.isEmpty && aAsset != bAsset
                })
            else { throw ContractError.invalid("topics.pairs/caseIds") }
        }
        for round in agentRounds {
            try validateIDs(round.results.map(\.id), "agentRounds.results")
        }
        for item in collectedItems {
            try item.mobileItem.validate()
            for previous in item.editHistory {
                try previous.validate()
                guard previous.itemId == item.itemId, previous.caseId == item.caseId else {
                    throw ContractError.invalid("collectedItems.editHistory.identity")
                }
            }
        }
        for video in originals.videos {
            guard let components = URLComponents(string: video.url),
                ["https", "http"].contains(components.scheme?.lowercased() ?? ""),
                let host = components.host, !host.isEmpty,
                video.timepoints.allSatisfy({ $0.seconds.isFinite && $0.seconds >= 0 })
            else { throw ContractError.invalid("videos.url/timepoints") }
        }
        let timestamps =
            figureNotes.map(\.updatedAt) + textHighlights.map(\.updatedAt)
            + brainstorms.map(\.updatedAt) + topics.map(\.updatedAt) + agentRounds.map(\.updatedAt)
            + obsidianCandidates.map(\.updatedAt) + snapshots.map(\.capturedAt)
            + originals.captures.compactMap(\.capturedAt)
        for timestamp in timestamps { _ = try WorkbenchTime.instant(timestamp) }
    }

    private func validateAnchor(caseID: String, revision: String) throws {
        try validateIDs([caseID], "caseId")
        try validateIDs([revision], "caseRevision")
    }

    private func validateHistory(_ edits: [NoteEdit]) throws {
        for edit in edits {
            try edit.pin?.validate()
            _ = try WorkbenchTime.instant(edit.updatedAt)
        }
    }
}

public struct ResearchCase: Codable, Sendable, Equatable {
    public var id: String
    public var title: String
    public var dek: String
    public var question: String
    public var sections: [ResearchSection]
    public var sources: [ResearchSource]
    public var channels: [ResearchChannel]
    public var openQuestions: [String]
    public var visualReferences: [VisualReference]
    public var revision: String?
    public var contentHash: String?
    public var valueType: String?
    public var themes: [String]?
    public var webEdition: WebEdition?
    public var evidenceBoundary: String?

    public init(
        id: String, title: String, dek: String, question: String, sections: [ResearchSection],
        sources: [ResearchSource], channels: [ResearchChannel], openQuestions: [String],
        visualReferences: [VisualReference], revision: String? = nil, contentHash: String? = nil,
        valueType: String? = nil, themes: [String]? = nil, webEdition: WebEdition? = nil,
        evidenceBoundary: String? = nil
    ) {
        self.id = id
        self.title = title
        self.dek = dek
        self.question = question
        self.sections = sections
        self.sources = sources
        self.channels = channels
        self.openQuestions = openQuestions
        self.visualReferences = visualReferences
        self.revision = revision
        self.contentHash = contentHash
        self.valueType = valueType
        self.themes = themes
        self.webEdition = webEdition
        self.evidenceBoundary = evidenceBoundary
    }
}

public struct ResearchChannel: Codable, Sendable, Equatable {
    public var channel: String
    public var finding: String
    public var sourceIds: [String]
    public init(channel: String, finding: String, sourceIds: [String]) {
        self.channel = channel
        self.finding = finding
        self.sourceIds = sourceIds
    }
}

public struct ResearchSection: Codable, Sendable, Equatable {
    public var title: String
    public var paragraphs: [String]
    public var sourceIds: [String]
    public init(title: String, paragraphs: [String], sourceIds: [String]) {
        self.title = title
        self.paragraphs = paragraphs
        self.sourceIds = sourceIds
    }
}

public struct ResearchSource: Codable, Sendable, Equatable {
    public var id: String
    public var title: String
    public var publisher: String
    public var url: String
    public var note: String
    public init(id: String, title: String, publisher: String, url: String, note: String) {
        self.id = id
        self.title = title
        self.publisher = publisher
        self.url = url
        self.note = note
    }
}

public struct VisualReference: Codable, Sendable, Equatable {
    public var label: String
    public var observation: String
    public var url: String
    public var sourcePageUrl: String
    public var asset: String
    public var sha256: String
    public var displayRights: String
    public var observedAt: String
    public init(
        label: String, observation: String, url: String, sourcePageUrl: String, asset: String,
        sha256: String, displayRights: String, observedAt: String
    ) {
        self.label = label
        self.observation = observation
        self.url = url
        self.sourcePageUrl = sourcePageUrl
        self.asset = asset
        self.sha256 = sha256
        self.displayRights = displayRights
        self.observedAt = observedAt
    }
}

public struct WebEdition: Codable, Sendable, Equatable {
    public var representativeAsset: String
    public var body: String
    public init(representativeAsset: String, body: String) {
        self.representativeAsset = representativeAsset
        self.body = body
    }
}

public struct ResearchCaseIndex: Codable, Sendable, Equatable {
    public var edition: String
    public var cases: [ResearchCaseIndexEntry]
    public var leads: [ResearchLead]
    public init(edition: String, cases: [ResearchCaseIndexEntry], leads: [ResearchLead]) {
        self.edition = edition
        self.cases = cases
        self.leads = leads
    }
}

public struct ResearchCaseIndexEntry: Codable, Sendable, Equatable {
    public var id: String
    public var file: String
    public init(id: String, file: String) {
        self.id = id
        self.file = file
    }
}

public struct ResearchLead: Codable, Sendable, Equatable {
    public var id: String
    public var title: String
    public var dek: String
    public var url: String
    public init(id: String, title: String, dek: String, url: String) {
        self.id = id
        self.title = title
        self.dek = dek
        self.url = url
    }
}

public struct OriginalIndex: Codable, Sendable, Equatable {
    public var schemaVersion: String
    public var articles: [OriginalArticle]
    public var images: [OriginalImage]
    public var files: [OriginalFile]
    public var captures: [OriginalCapture]
    public var videos: [ExternalVideoReference]
    public init(
        schemaVersion: String = "mkthot-original-index-1", articles: [OriginalArticle] = [],
        images: [OriginalImage] = [], files: [OriginalFile] = [], captures: [OriginalCapture] = [],
        videos: [ExternalVideoReference] = []
    ) {
        self.schemaVersion = schemaVersion
        self.articles = articles
        self.images = images
        self.files = files
        self.captures = captures
        self.videos = videos
    }
}

public struct OriginalArticle: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var body: [String]
    public var localFileId: String?
    public var imageIds: [String]
    public var revision: String?
    public var contentHash: String?
    public var publishedAt: String?
    public var dateKind: String?
    public var valueType: String?
    public var themes: [String]
    public var learning: OriginalLearning?
    public var whyWorth: String?
    public var value: String?
    public var boundary: String?
    public var sources: [ResearchSource]
    public var visualReferences: [VisualReference]
    public var editorialStatus: String?
    public var editorialReason: String?
    public var catalogStatus: String?
    public init(
        id: String, title: String, body: [String] = [], localFileId: String? = nil,
        imageIds: [String] = [], revision: String? = nil, contentHash: String? = nil,
        publishedAt: String? = nil, dateKind: String? = nil, valueType: String? = nil,
        themes: [String] = [], learning: OriginalLearning? = nil, whyWorth: String? = nil,
        value: String? = nil, boundary: String? = nil, sources: [ResearchSource] = [],
        visualReferences: [VisualReference] = [], editorialStatus: String? = nil,
        editorialReason: String? = nil, catalogStatus: String? = nil
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.localFileId = localFileId
        self.imageIds = imageIds
        self.revision = revision
        self.contentHash = contentHash
        self.publishedAt = publishedAt
        self.dateKind = dateKind
        self.valueType = valueType
        self.themes = themes
        self.learning = learning
        self.whyWorth = whyWorth
        self.value = value
        self.boundary = boundary
        self.sources = sources
        self.visualReferences = visualReferences
        self.editorialStatus = editorialStatus
        self.editorialReason = editorialReason
        self.catalogStatus = catalogStatus
    }
}

public struct OriginalLearning: Codable, Sendable, Equatable {
    public var question: String
    public var mechanisms: [String]
    public init(question: String, mechanisms: [String] = []) {
        self.question = question
        self.mechanisms = mechanisms
    }
}

public struct OriginalImage: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var archive: String?
    public var member: String?
    public var url: String?
    public var label: String?
    public var bytes: Int?
    public init(
        id: String, archive: String? = nil, member: String? = nil, url: String? = nil,
        label: String? = nil, bytes: Int? = nil
    ) {
        self.id = id
        self.archive = archive
        self.member = member
        self.url = url
        self.label = label
        self.bytes = bytes
    }
}

public struct OriginalFile: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var path: String
    public var name: String?
    public var sha256: String?
    public var bytes: Int?
    public init(id: String, path: String, sha256: String? = nil, bytes: Int? = nil, name: String? = nil) {
        self.id = id
        self.path = path
        self.name = name
        self.sha256 = sha256
        self.bytes = bytes
    }
}

public enum OriginalCaptureKind: String, Codable, Sendable { case photo, screenshot }
public struct OriginalCapture: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var kind: OriginalCaptureKind
    public var path: String
    public var title: String?
    public var capturedAt: String?
    public init(
        id: String, kind: OriginalCaptureKind, path: String, title: String? = nil,
        capturedAt: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.path = path
        self.title = title
        self.capturedAt = capturedAt
    }
}

public struct VideoTimepointNote: Codable, Sendable, Equatable {
    public var seconds: Double
    public var note: String
    public init(seconds: Double, note: String) {
        self.seconds = seconds
        self.note = note
    }
}
public struct ExternalVideoReference: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var url: String
    public var cover: String?
    public var timepoints: [VideoTimepointNote]
    public init(
        id: String, title: String, url: String, cover: String? = nil,
        timepoints: [VideoTimepointNote] = []
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.cover = cover
        self.timepoints = timepoints
    }
}
