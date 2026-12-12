import MKTHOTCore
import XCTest

@testable import MKTHOTApp

final class HistoricalAnnotationTests: XCTestCase {
    func testOldRevisionNotesHighlightsAndDraftsRemainIndexed() {
        let note = FigureNote(
            id: "note", caseId: "case", caseRevision: "v2-r1", asset: "old.png",
            text: "旧图批注", updatedAt: "2026-01-01T00:00:00Z")
        let highlight = TextHighlight(
            id: "highlight", caseId: "case", caseRevision: "v2-r0", sectionIndex: 0,
            quote: "旧正文", occurrence: 0, comment: "旧正文批注",
            updatedAt: "2026-01-01T00:00:00Z")
        let draft = ReaderNoteDraft(
            id: "draft", caseID: "case", asset: "older.png", revision: "v2-r0",
            text: "未提交草稿", pin: .init(x: 0.2, y: 0.3), withdrawn: false)

        XCTAssertEqual(
            HistoricalAnnotationIndex.revisions(
                caseID: "case", currentRevision: "v2-r2",
                notes: [note], highlights: [highlight], drafts: [draft]),
            ["v2-r0", "v2-r1"])
    }
}
