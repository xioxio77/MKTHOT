import Foundation

public struct AgentAssetSelection: Codable, Sendable, Equatable {
    public var caseId: String
    public var caseRevision: String
    public var asset: String

    public init(caseId: String, caseRevision: String, asset: String) {
        self.caseId = caseId
        self.caseRevision = caseRevision
        self.asset = asset
    }
}

public struct AgentTopicPairSelection: Codable, Sendable, Equatable {
    public var topicId: String
    public var a: String
    public var b: String
    public var aAsset: String?
    public var bAsset: String?

    public init(
        topicId: String,
        a: String,
        b: String,
        aAsset: String? = nil,
        bAsset: String? = nil
    ) {
        self.topicId = topicId
        self.a = a
        self.b = b
        self.aAsset = aAsset
        self.bAsset = bAsset
    }
}

/// Every field is an explicit allow-list. Empty fields export no corresponding content.
public struct AgentPackSelection: Codable, Sendable, Equatable {
    public var assets: [AgentAssetSelection]
    public var figureNoteIds: [String]
    public var textHighlightIds: [String]
    public var brainstormIds: [String]
    public var topicBrainstormIds: [String]
    public var topicPairs: [AgentTopicPairSelection]

    public init(
        assets: [AgentAssetSelection] = [],
        figureNoteIds: [String] = [],
        textHighlightIds: [String] = [],
        brainstormIds: [String] = [],
        topicBrainstormIds: [String] = [],
        topicPairs: [AgentTopicPairSelection] = []
    ) {
        self.assets = assets
        self.figureNoteIds = figureNoteIds
        self.textHighlightIds = textHighlightIds
        self.brainstormIds = brainstormIds
        self.topicBrainstormIds = topicBrainstormIds
        self.topicPairs = topicPairs
    }

    private enum CodingKeys: String, CodingKey {
        case assets, figureNoteIds, textHighlightIds, brainstormIds, topicBrainstormIds, topicPairs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        assets = try container.decodeIfPresent([AgentAssetSelection].self, forKey: .assets) ?? []
        figureNoteIds = try container.decodeIfPresent([String].self, forKey: .figureNoteIds) ?? []
        textHighlightIds = try container.decodeIfPresent([String].self, forKey: .textHighlightIds) ?? []
        brainstormIds = try container.decodeIfPresent([String].self, forKey: .brainstormIds) ?? []
        topicBrainstormIds = try container.decodeIfPresent([String].self, forKey: .topicBrainstormIds) ?? []
        topicPairs = try container.decodeIfPresent([AgentTopicPairSelection].self, forKey: .topicPairs) ?? []
    }
}

public struct MarkdownExportResult: Sendable, Equatable {
    public var markdown: String
    public var unresolvedSelections: [String]

    public init(markdown: String, unresolvedSelections: [String] = []) {
        self.markdown = markdown
        self.unresolvedSelections = unresolvedSelections
    }
}

public enum AgentPackExporter {
    public static func export(
        workspace: PrivateWorkspace,
        selection: AgentPackSelection,
        title: String = "MKTHOT Agent 续聊包"
    ) -> MarkdownExportResult {
        var sections = ["# \(title)", "",
            "> 只使用包内证据。素材引用仅含链接和图注，未另附原图时请勿补写画面细节。",
            "> 请区分可核实的事实、已有判断和待核问题。不得编造来源或效果数据。请将新判断分条列出，方便逐项复核。"]
        var unresolved: [String] = []

        if !selection.assets.isEmpty {
            sections.append(contentsOf: ["", "## 已选原作"])
            for selected in selection.assets {
                let records = workspace.catalog + workspace.snapshots.map(\.record)
                guard
                    let reference = records.lazy
                        .filter({
                            $0.id == selected.caseId && (try? $0.anchorRevision()) == selected.caseRevision
                        })
                        .flatMap(\.visualReferences)
                        .first(where: { $0.asset == selected.asset })
                else {
                    unresolved.append("asset:\(selected.caseId):\(selected.caseRevision):\(selected.asset)")
                    continue
                }
                sections.append(
                    "### \(reference.label)\n\n- 案例：\(selected.caseId)\n- 回源：\(reference.sourcePageUrl)\n- 原链：\(reference.url)\n\n\(reference.observation)"
                )
            }
        }

        appendSelected(
            ids: selection.figureNoteIds,
            items: workspace.figureNotes.filter { !$0.withdrawn },
            id: \.id,
            label: "figureNote",
            heading: "已选图上旁批",
            unresolved: &unresolved,
            sections: &sections
        ) { note in
            "### \(note.caseId)\n\n\(note.text)"
        }

        appendSelected(
            ids: selection.textHighlightIds,
            items: workspace.textHighlights.filter { !$0.withdrawn },
            id: \.id,
            label: "textHighlight",
            heading: "已选正文批注",
            unresolved: &unresolved,
            sections: &sections
        ) { highlight in
            var body = "> \(highlight.quote)"
            if !highlight.comment.isEmpty { body += "\n\n\(highlight.comment)" }
            return "### \(highlight.caseId) · 第 \(highlight.sectionIndex + 1) 节\n\n\(body)"
        }

        appendSelected(
            ids: selection.brainstormIds,
            items: workspace.brainstorms.filter { !$0.withdrawn },
            id: \.id,
            label: "brainstorm",
            heading: "已选脑暴",
            unresolved: &unresolved,
            sections: &sections
        ) { brainstorm in
            "### \(brainstorm.title)\n\n\(brainstorm.bodyMarkdown)"
        }

        appendSelected(
            ids: selection.topicBrainstormIds,
            items: workspace.topics.filter { !$0.brainstormMarkdown.isEmpty },
            id: \.id,
            label: "topicBrainstorm",
            heading: "已选专题脑暴",
            unresolved: &unresolved,
            sections: &sections
        ) { topic in
            "### \(topic.title)\n\n\(topic.brainstormMarkdown)"
        }

        if !selection.topicPairs.isEmpty {
            sections.append(contentsOf: ["", "## 已选对比判断"])
            for selected in selection.topicPairs {
                guard let topic = workspace.topics.first(where: { $0.id == selected.topicId }) else {
                    unresolved.append(unresolvedTopicPair(selected))
                    continue
                }
                let matches = topic.pairs.filter {
                    $0.a == selected.a && $0.b == selected.b
                        && $0.aAsset == selected.aAsset && $0.bAsset == selected.bAsset
                }
                guard matches.count == 1, let pair = matches.first else {
                    unresolved.append(unresolvedTopicPair(selected))
                    continue
                }
                let aLabel = pair.aAsset.map { "\(pair.a) · \($0)" } ?? pair.a
                let bLabel = pair.bAsset.map { "\(pair.b) · \($0)" } ?? pair.b
                sections.append("### \(aLabel) vs \(bLabel)\n\n\(pair.judgment)")
            }
        }

        return MarkdownExportResult(
            markdown: sections.joined(separator: "\n") + "\n", unresolvedSelections: unresolved)
    }

    public static func write(_ result: MarkdownExportResult, to url: URL) throws {
        try AtomicJSONStore.write(Data(result.markdown.utf8), to: url)
    }

    private static func appendSelected<Item>(
        ids: [String],
        items: [Item],
        id: KeyPath<Item, String>,
        label: String,
        heading: String,
        unresolved: inout [String],
        sections: inout [String],
        render: (Item) -> String
    ) {
        guard !ids.isEmpty else { return }
        sections.append(contentsOf: ["", "## \(heading)"])
        for selectedId in ids {
            guard let item = items.first(where: { $0[keyPath: id] == selectedId }) else {
                unresolved.append("\(label):\(selectedId)")
                continue
            }
            sections.append(render(item))
        }
    }

    private static func unresolvedTopicPair(_ selection: AgentTopicPairSelection) -> String {
        let base = "topicPair:\(selection.topicId):\(selection.a):\(selection.b)"
        guard let aAsset = selection.aAsset, let bAsset = selection.bAsset else { return base }
        return "\(base):\(aAsset):\(bAsset)"
    }
}

/// Converts a pasted or imported Agent response into independently reviewable
/// findings. Markdown headings provide context but are not themselves findings.
public enum AgentResultParser {
    public static func parse(_ text: String) -> [String] {
        let normalized = text.replacing("\r\n", with: "\n").replacing("\r", with: "\n")
        var results: [String] = []
        var paragraph: [String] = []

        func flushParagraph() {
            let value = paragraph.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { results.append(value) }
            paragraph.removeAll(keepingCapacity: true)
        }

        for line in normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flushParagraph()
                continue
            }
            let headingMarks = trimmed.prefix { $0 == "#" }
            if (1...6).contains(headingMarks.count), trimmed.dropFirst(headingMarks.count).first?.isWhitespace != false {
                flushParagraph()
                continue
            }
            if let item = markdownListItem(in: trimmed) {
                flushParagraph()
                paragraph.append(item)
                continue
            }
            paragraph.append(trimmed)
        }
        flushParagraph()

        var seen = Set<String>()
        return results.filter { seen.insert($0).inserted }
    }

    private static func markdownListItem(in line: String) -> String? {
        for prefix in ["- ", "* ", "+ ", "• "] where line.hasPrefix(prefix) {
            let value = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : value
        }
        let number = line.prefix(while: \.isNumber)
        guard !number.isEmpty, let separator = line[number.endIndex...].first,
              [".", ")", "、", "）"].contains(separator) else { return nil }
        let body = line[line.index(after: number.endIndex)...]
        // Do not split decimal numbers such as "1.5" into list items.
        guard separator != "." || body.first?.isWhitespace == true else { return nil }
        let value = body.trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }
}

public enum ObsidianDraftExporter {
    public static func export(
        workspace: PrivateWorkspace,
        candidateIds: [String]
    ) -> MarkdownExportResult {
        var output = ["# MKTHOT 沉淀候选"]
        var unresolved: [String] = []
        for candidateId in candidateIds {
            guard let candidate = workspace.obsidianCandidates.first(where: { $0.id == candidateId }) else {
                unresolved.append("obsidianCandidate:\(candidateId)")
                continue
            }
            output.append("## \(candidate.title)\n\n\(candidate.bodyMarkdown)")
        }
        return MarkdownExportResult(
            markdown: output.joined(separator: "\n\n") + "\n", unresolvedSelections: unresolved)
    }

    @discardableResult
    public static func write(_ result: MarkdownExportResult, to store: PrivateWorkspaceStore) throws -> URL {
        let url = try store.preparedExportDirectory()
            .appendingPathComponent("\(UUID().uuidString).md")
        try AtomicJSONStore.write(Data(result.markdown.utf8), to: url)
        return url
    }
}
