import Foundation
import MKTHOTCore

enum ArticleURLRoute {
    case figure, web, blocked
}

extension WorkbenchModel {
    func articleURLRoute(_ url: URL, in item: ResearchCase) -> ArticleURLRoute {
        if openArticleURL(url, in: item) { return .figure }
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              url.host?.isEmpty == false else { return .blocked }
        return .web
    }

    @discardableResult
    func openArticleURL(_ url: URL, in researchCase: ResearchCase) -> Bool {
        guard selectedCaseID == researchCase.id,
              url.scheme == "mkthot-figure", let host = url.host, let number = Int(host),
              number > 0,
              researchCase.visualReferences.indices.contains(number - 1) else { return false }
        selectAsset(researchCase.visualReferences[number - 1].asset)
        return true
    }

    @discardableResult
    func openSource(_ sourceID: String, in researchCase: ResearchCase) -> Bool {
        guard selectedCaseID == researchCase.id,
              researchCase.sources.contains(where: { $0.id == sourceID }) else { return false }
        focusedSourceID = sourceID
        readerTab = .sources
        return true
    }

    @discardableResult
    func openTextHighlight(_ highlight: TextHighlight) -> Bool {
        guard let researchCase = cases.first(where: { $0.id == highlight.caseId }),
              (try? researchCase.anchorRevision()) == highlight.caseRevision,
              researchCase.sections.indices.contains(highlight.sectionIndex),
              ArticleMarkdownParser.paragraphIndex(of: highlight.quote, occurrence: highlight.occurrence,
                in: researchCase.sections[highlight.sectionIndex].paragraphs) != nil else { return false }
        selectCase(researchCase.id, asset: highlight.linkedAsset)
        focusedHighlightID = highlight.id
        readerTab = .article
        articleJumpRequest = UUID()
        return true
    }
}
