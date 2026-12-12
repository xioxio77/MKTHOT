import Foundation
import MKTHOTCore

extension WorkbenchModel {
    @discardableResult
    func flushTopicEdits() -> Bool {
        topicDrafts.flushAll()
    }

    @discardableResult
    func saveTopic(_ topic: Topic) -> Bool {
        let saved = mutate { try store.upsertTopic(topic) }
        if saved {
            selectedTopicID = topic.id
            topicDrafts.acceptSaved(topicID: topic.id, text: topic.brainstormMarkdown)
        }
        return saved
    }

    @discardableResult
    func deleteTopic(_ topicID: String) -> Bool {
        let deleted = mutate { try store.deleteTopic(id: topicID) }
        guard deleted else { return false }
        if selectedTopicID == topicID {
            selectedTopicID = workspace.topics.first?.id
        }
        return true
    }

    @discardableResult
    func addCase(_ caseID: String, toTopic topicID: String, note: String? = nil) -> Bool {
        guard var topic = workspace.topics.first(where: { $0.id == topicID }) else { return false }
        if !topic.caseIds.contains(caseID) { topic.caseIds.append(caseID) }
        if let note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let prefix = topic.brainstormMarkdown.isEmpty ? "" : "\n\n"
            topic.brainstormMarkdown += prefix + note
        }
        topic.updatedAt = WorkbenchTime.now()
        return saveTopic(topic)
    }

    @discardableResult
    func saveJudgment(_ text: String, topicID: String, pair target: TopicPair) -> Bool {
        guard var topic = workspace.topics.first(where: { $0.id == topicID }) else { return false }
        let matches = topic.pairs.indices.filter { index in
            let pair = topic.pairs[index]
            return pair.a == target.a && pair.b == target.b
                && pair.aAsset == target.aAsset && pair.bAsset == target.bAsset
        }
        guard matches.count == 1, let index = matches.first else {
            errorMessage = "无法唯一定位这条案例对照，请先在专题中删除重复对照。"
            return false
        }
        let draftKey = target.draftKey
        guard topic.pairs[index].judgment != text else {
            topicDrafts.discardJudgment(topicID: topicID, pair: draftKey)
            return true
        }
        topic.pairs[index].judgment = text
        topic.updatedAt = WorkbenchTime.now()
        // A delayed save for the previous pair must not navigate back to its topic.
        let saved = mutate { try store.upsertTopic(topic) }
        if saved { topicDrafts.discardJudgment(topicID: topicID, pair: draftKey) }
        return saved
    }

    @discardableResult
    func saveTopicBrainstorm(_ text: String, topicID: String) -> Bool {
        guard var topic = workspace.topics.first(where: { $0.id == topicID }) else { return false }
        guard topic.brainstormMarkdown != text else { return true }
        topic.brainstormMarkdown = text
        topic.updatedAt = WorkbenchTime.now()
        return mutate { try store.upsertTopic(topic) }
    }
}
