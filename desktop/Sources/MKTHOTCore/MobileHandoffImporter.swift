import Foundation

private struct FieldName: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

private func checkFields(_ decoder: Decoder, allowed: Set<String>) throws {
    let object = try decoder.container(keyedBy: FieldName.self)
    guard Set(object.allKeys.map(\.stringValue)).isSubset(of: allowed) else {
        throw ContractError.invalid("unknown mobile handoff field")
    }
}

extension MobileItem {
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, allowed: Set(CodingKeys.allCases.map(\.rawValue)))
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            itemId: fields.decode(String.self, forKey: .itemId),
            caseId: fields.decode(String.self, forKey: .caseId),
            asset: fields.decodeIfPresent(String.self, forKey: .asset),
            figureNumber: fields.decodeIfPresent(Int.self, forKey: .figureNumber),
            kind: fields.decode(MobileKind.self, forKey: .kind),
            note: fields.decodeIfPresent(String.self, forKey: .note),
            updatedAt: fields.decode(String.self, forKey: .updatedAt),
            withdrawn: fields.decode(Bool.self, forKey: .withdrawn))
        try validate()
    }

    func validate() throws {
        guard [itemId, caseId].allSatisfy({
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) else {
            throw ContractError.invalid("mobile item identity")
        }
        guard figureNumber.map({ $0 >= 1 }) ?? true else {
            throw ContractError.invalid("mobile item figureNumber")
        }
        _ = try WorkbenchTime.instant(updatedAt)
    }

    // The importer matches itemId and compares updatedAt as instants (including timezone offsets).
    fileprivate func sameContent(as other: MobileItem) -> Bool {
        itemId == other.itemId && caseId == other.caseId && asset == other.asset && figureNumber == other.figureNumber
            && kind == other.kind
            && note == other.note && withdrawn == other.withdrawn
    }
}

extension MobileHandoff {
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, allowed: Set(CodingKeys.allCases.map(\.rawValue)))
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            schemaVersion: fields.decode(String.self, forKey: .schemaVersion),
            exportedAt: fields.decode(String.self, forKey: .exportedAt),
            deviceLabel: fields.decode(String.self, forKey: .deviceLabel),
            items: fields.decode([MobileItem].self, forKey: .items))
        guard schemaVersion == Self.version, deviceLabel == Self.device,
            Set(items.map(\.itemId)).count == items.count
        else {
            throw ContractError.invalid("mobile schemaVersion/deviceLabel/duplicate itemId")
        }
        _ = try WorkbenchTime.instant(exportedAt)
    }
}

extension CollectedItem {
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, allowed: Set(CodingKeys.allCases.map(\.rawValue)))
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            itemId: fields.decode(String.self, forKey: .itemId),
            caseId: fields.decode(String.self, forKey: .caseId),
            asset: fields.decodeIfPresent(String.self, forKey: .asset),
            figureNumber: fields.decodeIfPresent(Int.self, forKey: .figureNumber),
            kind: fields.decode(MobileKind.self, forKey: .kind),
            note: fields.decodeIfPresent(String.self, forKey: .note),
            updatedAt: fields.decode(String.self, forKey: .updatedAt),
            withdrawn: fields.decode(Bool.self, forKey: .withdrawn),
            editHistory: fields.decode([MobileItem].self, forKey: .editHistory))
        try mobileItem.validate()
    }

    var mobileItem: MobileItem {
        MobileItem(
            itemId: itemId, caseId: caseId, asset: asset, figureNumber: figureNumber,
            kind: kind, note: note,
            updatedAt: updatedAt, withdrawn: withdrawn)
    }

    fileprivate init(_ item: MobileItem, history: [MobileItem] = []) {
        self.init(
            itemId: item.itemId, caseId: item.caseId, asset: item.asset,
            figureNumber: item.figureNumber, kind: item.kind,
            note: item.note, updatedAt: item.updatedAt, withdrawn: item.withdrawn, editHistory: history)
    }
}

public struct MobileImportReport: Sendable, Equatable {
    public internal(set) var inserted = 0
    public internal(set) var updated = 0
    public internal(set) var unchanged = 0
    public internal(set) var stale = 0
}

public enum MobileHandoffImporter {
    @discardableResult
    public static func importFile(_ url: URL, into store: PrivateWorkspaceStore) throws -> MobileImportReport
    {
        guard url.isFileURL else { throw ContractError.invalid("handoff file URL") }
        return try importData(Data(contentsOf: url), into: store)
    }

    @discardableResult
    public static func importData(_ data: Data, into store: PrivateWorkspaceStore) throws
        -> MobileImportReport
    {
        let package = try JSONDecoder().decode(MobileHandoff.self, from: data)
        var report = MobileImportReport()
        try store.transaction { state in
            var indices = Dictionary(
                uniqueKeysWithValues: state.collectedItems.enumerated().map {
                    ($0.element.itemId, $0.offset)
                })
            for item in package.items {
                guard let index = indices[item.itemId] else {
                    indices[item.itemId] = state.collectedItems.count
                    state.collectedItems.append(CollectedItem(item))
                    report.inserted += 1
                    continue
                }
                let existing = state.collectedItems[index]
                guard existing.caseId == item.caseId else {
                    throw ContractError.invalid("itemId has conflicting caseId: " + item.itemId)
                }
                let incomingTime = try WorkbenchTime.instant(item.updatedAt)
                let localTime = try WorkbenchTime.instant(existing.updatedAt)
                if incomingTime < localTime {
                    report.stale += 1
                    continue
                }
                let previous = existing.mobileItem
                let sameContent = previous.sameContent(as: item)
                if incomingTime == localTime {
                    guard sameContent else {
                        throw ContractError.invalid(
                            "itemId has conflicting edits at equal time: " + item.itemId)
                    }
                    report.unchanged += 1
                    continue
                }
                let history = sameContent ? existing.editHistory : existing.editHistory + [previous]
                state.collectedItems[index] = CollectedItem(item, history: history)
                report.updated += 1
            }
        }
        return report
    }
}
