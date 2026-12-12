import Foundation

enum ArticleMarkdownBlock: Equatable {
    case paragraph(String)
    case unorderedList([String])
    case table(headers: [String], rows: [[String]])
}

@MainActor
enum ArticleMarkdownParser {
    private static let separatorCell = /^\s*:?-{3,}:?\s*$/
    private static let figureAnchor = /\[\s*图\s*([0-9]+)\s*\]/

    static func blocks(from source: String) -> [ArticleMarkdownBlock] {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var result: [ArticleMarkdownBlock] = []
        var index = 0
        while index < lines.count {
            let line = lines[index]
            if index + 1 < lines.count,
                let headers = tableCells(in: line),
                let separators = tableCells(in: lines[index + 1]),
                headers.count == separators.count,
                separators.allSatisfy({ $0.wholeMatch(of: separatorCell) != nil })
            {
                index += 2
                var rows: [[String]] = []
                while index < lines.count, let row = tableCells(in: lines[index]), row.count == headers.count {
                    rows.append(row)
                    index += 1
                }
                result.append(.table(headers: headers, rows: rows))
                continue
            }
            if line.hasPrefix("- ") {
                var items: [String] = []
                while index < lines.count, lines[index].hasPrefix("- ") {
                    items.append(String(lines[index].dropFirst(2)))
                    index += 1
                }
                result.append(.unorderedList(items))
                continue
            }
            if !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                result.append(.paragraph(line))
            }
            index += 1
        }
        return result
    }

    static func attributed(from source: String, figureCount: Int) -> AttributedString {
        var attributed = (try? AttributedString(markdown: source,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(source)
        let rendered = String(attributed.characters)
        for match in rendered.matches(of: figureAnchor) {
            guard let number = Int(match.1), number > 0, number <= figureCount else { continue }
            let lowerOffset = rendered[..<match.range.lowerBound].count
            let length = rendered[match.range].count
            let lower = attributed.characters.index(attributed.characters.startIndex, offsetBy: lowerOffset)
            let upper = attributed.characters.index(lower, offsetBy: length)
            let range = lower..<upper
            let isCode = attributed[range].runs.contains {
                $0.inlinePresentationIntent?.contains(.code) == true
            }
            guard !isCode else { continue }
            attributed[range].link = URL(string: "mkthot-figure://\(number)")
        }
        return attributed
    }

    static func paragraphIndex(of quote: String, occurrence: Int, in paragraphs: [String]) -> Int? {
        guard !quote.isEmpty, occurrence >= 0 else { return nil }
        var seen = 0
        for (index, paragraph) in paragraphs.enumerated() {
            var remainder = paragraph[...]
            while let range = remainder.range(of: quote) {
                if seen == occurrence { return index }
                seen += 1
                remainder = remainder[range.upperBound...]
            }
        }
        return nil
    }

    static func occurrence(of quote: String, beforeParagraph index: Int, in paragraphs: [String]) -> Int {
        guard !quote.isEmpty else { return 0 }
        return paragraphs.prefix(index).reduce(into: 0) { count, paragraph in
            var remainder = paragraph[...]
            while let range = remainder.range(of: quote) {
                count += 1
                remainder = remainder[range.upperBound...]
            }
        }
    }

    private static func tableCells(in line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("|"), trimmed.hasSuffix("|") else { return nil }
        return trimmed.dropFirst().dropLast().split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
