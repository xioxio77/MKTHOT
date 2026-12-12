import Combine
import Foundation
import MKTHOTCore

extension TopicPair {
    var draftKey: String {
        [a, b, aAsset ?? "", bAsset ?? ""].joined(separator: "\u{0}")
    }
}

@MainActor
final class TopicDrafts: ObservableObject {
    @Published private(set) var brainstorms: [String: String] = [:]

    private struct PendingSave {
        let text: String
        let save: (String) -> Bool
    }

    private var pending: [String: PendingSave] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]

    func prepare(topicID: String, text: String) {
        guard brainstorms[topicID] == nil else { return }
        brainstorms[topicID] = text
    }

    func acceptSaved(topicID: String, text: String) {
        let key = brainstormKey(topicID)
        guard pending[key] == nil else { return }
        tasks[key]?.cancel()
        tasks[key] = nil
        pending[key] = nil
        brainstorms[topicID] = text
    }

    func text(for topicID: String, fallback: String) -> String {
        brainstorms[topicID] ?? fallback
    }

    func update(topicID: String, text: String, save: @escaping (String) -> Bool) {
        brainstorms[topicID] = text
        schedule(key: brainstormKey(topicID), text: text, save: save)
    }

    @discardableResult
    func flush(topicID: String) -> Bool {
        flush(key: brainstormKey(topicID))
    }

    func updateJudgment(
        topicID: String,
        pair: String,
        text: String,
        save: @escaping (String) -> Bool
    ) {
        schedule(key: judgmentKey(topicID, pair), text: text, save: save)
    }

    @discardableResult
    func flushJudgment(topicID: String, pair: String) -> Bool {
        flush(key: judgmentKey(topicID, pair))
    }

    func discardJudgment(topicID: String, pair: String) {
        let key = judgmentKey(topicID, pair)
        tasks[key]?.cancel()
        tasks[key] = nil
        pending[key] = nil
    }

    @discardableResult
    func flushAll() -> Bool {
        let ids = Array(pending.keys)
        return ids.reduce(true) { result, key in flush(key: key) && result }
    }

    private func schedule(key: String, text: String, save: @escaping (String) -> Bool) {
        pending[key] = PendingSave(text: text, save: save)
        tasks[key]?.cancel()
        tasks[key] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            _ = self?.flush(key: key)
        }
    }

    private func flush(key: String) -> Bool {
        tasks[key]?.cancel()
        tasks[key] = nil
        guard let edit = pending[key] else { return true }
        guard edit.save(edit.text) else { return false }
        pending[key] = nil
        return true
    }

    private func brainstormKey(_ topicID: String) -> String {
        "brainstorm\u{1f}" + topicID
    }

    private func judgmentKey(_ topicID: String, _ pair: String) -> String {
        "judgment\u{1f}" + topicID + "\u{1f}" + pair
    }
}
