import Foundation
import MKTHOTCore
import XCTest
@testable import MKTHOTApp

final class CandidateTests: XCTestCase {
    @MainActor
    func testCandidateCreateEditAndDeletePersistAcrossReloads() throws {
        let fixture = try CandidateFixture()
        addTeardownBlock { try? FileManager.default.removeItem(at: fixture.root) }

        let model = WorkbenchModel(paths: fixture.paths)
        var candidate = ObsidianCandidate(
            id: "candidate",
            title: "入口视线",
            bodyMarkdown: "先看到箭头，再看到品牌。",
            caseIds: [CandidateFixture.caseID],
            updatedAt: WorkbenchTime.now()
        )
        XCTAssertTrue(model.saveObsidianCandidate(candidate))
        XCTAssertEqual(model.workspace.obsidianCandidates, [candidate])

        candidate.bodyMarkdown = "先看到箭头，再看到品牌；结论仍需现场观察。"
        candidate.updatedAt = WorkbenchTime.now()
        XCTAssertTrue(model.saveObsidianCandidate(candidate))
        XCTAssertEqual(model.workspace.obsidianCandidates, [candidate])

        let reopened = WorkbenchModel(paths: fixture.paths)
        XCTAssertEqual(reopened.workspace.obsidianCandidates, [candidate])
        XCTAssertTrue(reopened.deleteObsidianCandidate(id: candidate.id))
        XCTAssertTrue(reopened.workspace.obsidianCandidates.isEmpty)
        XCTAssertTrue(WorkbenchModel(paths: fixture.paths).workspace.obsidianCandidates.isEmpty)
    }
}

private struct CandidateFixture {
    static let caseID = "case-a"
    let root: URL
    let paths: WorkbenchPaths

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkthot-candidate-tests-\(UUID().uuidString)", isDirectory: true)
        let repository = root.appendingPathComponent("repository", isDirectory: true)
        let content = repository.appendingPathComponent("app/content/research-cases", isDirectory: true)
        try FileManager.default.createDirectory(at: content, withIntermediateDirectories: true)
        let index = ResearchCaseIndex(
            edition: "candidate-tests",
            cases: [.init(id: Self.caseID, file: "case.json")],
            leads: []
        )
        let item = ResearchCase(
            id: Self.caseID,
            title: "案例 A",
            dek: "",
            question: "",
            sections: [],
            sources: [],
            channels: [],
            openQuestions: [],
            visualReferences: [],
            revision: "r1"
        )
        try JSONEncoder().encode(index).write(to: content.appendingPathComponent("index.json"))
        try JSONEncoder().encode(item).write(to: content.appendingPathComponent("case.json"))
        paths = WorkbenchPaths(environment: [
            "MKTHOT_REPOSITORY_ROOT": repository.path,
            "MKTHOT_PRIVATE_DIR": root.appendingPathComponent("private", isDirectory: true).path,
        ])
    }
}
