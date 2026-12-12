import Foundation
import MKTHOTCore
import XCTest
@testable import MKTHOTApp

final class ResearchOutputJourneyTests: XCTestCase {
    @MainActor
    func testJoiningWithANoteAndDelayedJudgmentStayWithTheirOriginalTopic() throws {
        let fixture = try ResearchOutputJourneyFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let model = WorkbenchModel(paths: fixture.paths)
        let ids = [ResearchOutputJourneyFixture.caseA, ResearchOutputJourneyFixture.caseB]
        let pair = TopicPair(a: ids[0], b: ids[1], judgment: "")
        let first = Topic(id: "first", title: "第一组", question: "比较什么？", caseIds: ids, pairs: [pair],
                          brainstormMarkdown: "原有备注", updatedAt: WorkbenchTime.now())
        XCTAssertTrue(model.saveTopic(first))
        XCTAssertTrue(model.addCase(ids[0], toTopic: first.id, note: "一条图上批注"))
        var second = first
        second.id = "second"
        XCTAssertTrue(model.saveTopic(second))
        XCTAssertTrue(model.saveJudgment("A、B 的差异", topicID: first.id, pair: pair))
        XCTAssertEqual(model.selectedTopicID, second.id)
        let persisted = try model.store.read()
        XCTAssertEqual(persisted.topics.first?.caseIds, ids)
        XCTAssertEqual(persisted.topics.first?.brainstormMarkdown, "原有备注\n\n一条图上批注")
        XCTAssertEqual(persisted.topics.first?.pairs.first?.judgment, "A、B 的差异")
        XCTAssertEqual(persisted.topics.last?.pairs.first?.judgment, "")
        XCTAssertTrue(model.deleteTopic(first.id))
        XCTAssertEqual(try model.store.read().topics.map(\.id), [second.id])
    }

    @MainActor
    func testSelectedJudgmentTravelsThroughAgentReviewIntoOneColdStartCandidateExport() throws {
        let fixture = try ResearchOutputJourneyFixture()
        addTeardownBlock { try? FileManager.default.removeItem(at: fixture.root) }
        let model = WorkbenchModel(paths: fixture.paths)

        // Start from one case, create its comparison topic, and save one intended judgment
        // alongside material that must remain private because it is never selected.
        model.selectCase(ResearchOutputJourneyFixture.caseA)
        XCTAssertEqual(model.selectedCaseID, ResearchOutputJourneyFixture.caseA)
        let selectedJudgment = "SELECTED_JUDGMENT：入口先给方向，再露出品牌。"
        let topic = Topic(
            id: "topic-journey",
            title: "入口信息顺序",
            question: "两案先给出什么？",
            caseIds: [ResearchOutputJourneyFixture.caseA, ResearchOutputJourneyFixture.caseB],
            pairs: [
                TopicPair(
                    a: ResearchOutputJourneyFixture.caseA,
                    b: ResearchOutputJourneyFixture.caseB,
                    judgment: selectedJudgment
                ),
                TopicPair(
                    a: ResearchOutputJourneyFixture.caseB,
                    b: ResearchOutputJourneyFixture.caseA,
                    judgment: "UNSELECTED_REVERSE：这个判断没有交给 Agent。"
                ),
            ],
            brainstormMarkdown: "UNSELECTED_BRAINSTORM：这段脑暴没有交给 Agent。",
            updatedAt: WorkbenchTime.now()
        )
        XCTAssertTrue(model.saveTopic(topic))
        XCTAssertEqual(model.selectedTopicID, topic.id)

        // The allow-list contains exactly the intended pair. Preparing a round captures
        // the generated Markdown, and registration persists that immutable snapshot.
        let selection = AgentPackSelection(topicPairs: [
            AgentTopicPairSelection(
                topicId: topic.id,
                a: ResearchOutputJourneyFixture.caseA,
                b: ResearchOutputJourneyFixture.caseB
            )
        ])
        let round = try XCTUnwrap(model.prepareAgentRound(
            title: "入口顺序复核",
            selection: selection,
            ownerCaseID: nil,
            ownerTopicID: topic.id,
            sourceCaseIDs: topic.caseIds
        ))
        XCTAssertTrue(round.exportedMarkdown.contains(selectedJudgment))
        XCTAssertFalse(round.exportedMarkdown.contains("UNSELECTED_REVERSE"))
        XCTAssertFalse(round.exportedMarkdown.contains("UNSELECTED_BRAINSTORM"))
        XCTAssertTrue(try model.store.read().agentRounds.isEmpty, "预览和取消文件面板均不应登记轮次")
        XCTAssertTrue(model.registerAgentRound(round))
        XCTAssertEqual(model.workspace.agentRounds.first?.exportedMarkdown, round.exportedMarkdown)

        // Returned discussion is split into findings, then reviewed independently.
        let adoptedText = "ADOPTED_AGENT_FINDING：把方向信息放在品牌之前。"
        let rejectedText = "REJECTED_AGENT_FINDING：把现场效果写成已验证事实。"
        XCTAssertTrue(model.appendAgentResults("- \(adoptedText)\n- \(rejectedText)", to: round.id))
        let pendingResults = try XCTUnwrap(model.workspace.agentRounds.first?.results)
        XCTAssertEqual(pendingResults.map(\.status), [.pending, .pending])
        let adopted = try XCTUnwrap(pendingResults.first { $0.text == adoptedText })
        let rejected = try XCTUnwrap(pendingResults.first { $0.text == rejectedText })
        XCTAssertTrue(model.setAgentResultStatus(.adopted, resultID: adopted.id, roundID: round.id))
        XCTAssertTrue(model.setAgentResultStatus(.rejected, resultID: rejected.id, roundID: round.id))
        XCTAssertTrue(model.registerAgentRound(round), "同一预览先复制后另存应复用同一快照")

        // Creating a candidate uses only the adopted finding and the topic's case links.
        let candidate = ObsidianCandidate(
            id: "candidate-from-adopted-result",
            title: "方向信息先于品牌",
            bodyMarkdown: adoptedText,
            caseIds: topic.caseIds,
            updatedAt: WorkbenchTime.now()
        )
        XCTAssertTrue(model.saveObsidianCandidate(candidate))

        // A fresh model proves the full journey was persisted. Manual Markdown export
        // emits the one explicitly selected candidate and nothing from unselected inputs.
        let coldStart = WorkbenchModel(paths: fixture.paths)
        let persistedRound = try XCTUnwrap(coldStart.workspace.agentRounds.first { $0.id == round.id })
        XCTAssertEqual(coldStart.workspace.agentRounds.count, 1)
        XCTAssertEqual(persistedRound.sourceCaseIds, topic.caseIds)
        XCTAssertEqual(persistedRound.exportedMarkdown, round.exportedMarkdown)
        XCTAssertEqual(try XCTUnwrap(persistedRound.results.first { $0.id == adopted.id }).status, .adopted)
        XCTAssertEqual(try XCTUnwrap(persistedRound.results.first { $0.id == rejected.id }).status, .rejected)
        XCTAssertEqual(coldStart.workspace.obsidianCandidates.filter { $0.id == candidate.id }, [candidate])

        let export = ObsidianDraftExporter.export(
            workspace: coldStart.workspace,
            candidateIds: [candidate.id]
        )
        XCTAssertTrue(export.unresolvedSelections.isEmpty)
        XCTAssertEqual(export.markdown.components(separatedBy: adoptedText).count - 1, 1)
        XCTAssertFalse(export.markdown.contains(selectedJudgment))
        XCTAssertFalse(export.markdown.contains("UNSELECTED_REVERSE"))
        XCTAssertFalse(export.markdown.contains("UNSELECTED_BRAINSTORM"))
        XCTAssertFalse(export.markdown.contains(rejectedText))
    }
}

private struct ResearchOutputJourneyFixture {
    static let caseA = "case-a"
    static let caseB = "case-b"

    let root: URL
    let paths: WorkbenchPaths

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkthot-research-output-journey-\(UUID().uuidString)", isDirectory: true)
        let repository = root.appendingPathComponent("repository", isDirectory: true)
        let content = repository.appendingPathComponent("app/content/research-cases", isDirectory: true)
        try FileManager.default.createDirectory(at: content, withIntermediateDirectories: true)

        let index = ResearchCaseIndex(
            edition: "research-output-journey",
            cases: [
                .init(id: Self.caseA, file: "case-a.json"),
                .init(id: Self.caseB, file: "case-b.json"),
            ],
            leads: []
        )
        try JSONEncoder().encode(index).write(to: content.appendingPathComponent("index.json"))
        try Self.writeCase(id: Self.caseA, title: "案例 A", to: content.appendingPathComponent("case-a.json"))
        try Self.writeCase(id: Self.caseB, title: "案例 B", to: content.appendingPathComponent("case-b.json"))

        paths = WorkbenchPaths(environment: [
            "MKTHOT_REPOSITORY_ROOT": repository.path,
            "MKTHOT_PRIVATE_DIR": root.appendingPathComponent("private", isDirectory: true).path,
        ])
    }

    private static func writeCase(id: String, title: String, to url: URL) throws {
        let item = ResearchCase(
            id: id,
            title: title,
            dek: "合成案例",
            question: "信息顺序如何影响理解？",
            sections: [],
            sources: [],
            channels: [],
            openQuestions: [],
            visualReferences: [],
            revision: "r1"
        )
        try JSONEncoder().encode(item).write(to: url)
    }
}
