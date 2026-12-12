import Foundation
import MKTHOTCore

extension WorkbenchModel {
    @discardableResult
    func prepareAgentRound(
        title: String,
        selection: AgentPackSelection,
        ownerCaseID: String?,
        ownerTopicID: String?,
        sourceCaseIDs: [String]
    ) -> AgentRound? {
        let hasSelection = !selection.assets.isEmpty
            || !selection.figureNoteIds.isEmpty
            || !selection.textHighlightIds.isEmpty
            || !selection.brainstormIds.isEmpty
            || !selection.topicBrainstormIds.isEmpty
            || !selection.topicPairs.isEmpty
        guard hasSelection else {
            errorMessage = "请先逐项勾选本轮要交出的内容。"
            return nil
        }

        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let roundTitle = cleanTitle.isEmpty ? "外部 Agent 讨论" : cleanTitle
        let export = AgentPackExporter.export(workspace: workspace, selection: selection, title: roundTitle)
        guard export.unresolvedSelections.isEmpty else {
            errorMessage = "有勾选项已失效，请关闭续聊面板后重试。\n" + export.unresolvedSelections.joined(separator: "\n")
            return nil
        }
        let round = AgentRound(
            id: UUID().uuidString,
            title: roundTitle,
            ownerCaseId: ownerCaseID,
            ownerTopicId: ownerTopicID,
            sourceCaseIds: sourceCaseIDs,
            exportedMarkdown: export.markdown,
            updatedAt: WorkbenchTime.now()
        )
        return round
    }

    @discardableResult
    func registerAgentRound(_ round: AgentRound) -> Bool {
        if workspace.agentRounds.contains(where: { $0.id == round.id }) { return true }
        return mutate { try store.upsertAgentRound(round) }
    }

    @discardableResult
    func appendAgentResults(_ text: String, to roundID: String) -> Bool {
        let findings = AgentResultParser.parse(text)
        guard !findings.isEmpty else {
            errorMessage = "没有识别到可复核的讨论结果。请粘贴段落或 Markdown 列表。"
            return false
        }
        guard var round = workspace.agentRounds.first(where: { $0.id == roundID }) else {
            errorMessage = "这一轮讨论已不存在。"
            return false
        }
        let existing = Set(round.results.map(\.text))
        round.results.append(contentsOf: findings.filter { !existing.contains($0) }.map {
            AgentResult(id: UUID().uuidString, text: $0, status: .pending)
        })
        round.updatedAt = WorkbenchTime.now()
        return mutate { try store.upsertAgentRound(round) }
    }

    @discardableResult
    func setAgentResultStatus(_ status: ReviewStatus, resultID: String, roundID: String) -> Bool {
        guard var round = workspace.agentRounds.first(where: { $0.id == roundID }),
              let index = round.results.firstIndex(where: { $0.id == resultID }) else {
            errorMessage = "这一条讨论结果已不存在。"
            return false
        }
        round.results[index].status = status
        round.updatedAt = WorkbenchTime.now()
        return mutate { try store.upsertAgentRound(round) }
    }

    @discardableResult
    func renameAgentRound(_ title: String, roundID: String) -> Bool {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty,
              var round = workspace.agentRounds.first(where: { $0.id == roundID }) else {
            errorMessage = "轮次标题不能为空。"
            return false
        }
        round.title = cleanTitle
        round.updatedAt = WorkbenchTime.now()
        return mutate { try store.upsertAgentRound(round) }
    }
}
