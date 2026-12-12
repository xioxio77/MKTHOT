import AppKit
import MKTHOTCore
import XCTest
@testable import MKTHOTApp

final class TopicDraftTests: XCTestCase {
    @MainActor
    func testClearedBrainstormFlushesOnceAndCancelsDebounce() async {
        let drafts = TopicDrafts()
        var saved: [String] = []

        drafts.prepare(topicID: "topic", text: "旧脑暴")
        drafts.update(topicID: "topic", text: "") { text in
            saved.append(text)
            return true
        }

        XCTAssertTrue(drafts.flush(topicID: "topic"))
        XCTAssertEqual(saved, [""])
        try? await Task.sleep(for: .milliseconds(750))
        XCTAssertEqual(saved, [""], "同步刷盘后，650ms 延迟任务不得再次保存")
    }

    @MainActor
    func testFlushAllIncludesPendingJudgment() {
        let drafts = TopicDrafts()
        var saved: [String] = []
        drafts.updateJudgment(topicID: "topic", pair: "a-b", text: "差异") { text in
            saved.append(text)
            return true
        }

        XCTAssertTrue(drafts.flushAll())
        XCTAssertEqual(saved, ["差异"])
    }

    @MainActor
    func testDeletingLastComparisonCancelsPendingClear() async throws {
        let drafts = TopicDrafts()
        var attempted = false
        drafts.updateJudgment(topicID: "topic", pair: "a-b", text: "") { _ in
            attempted = true
            return false
        }
        drafts.discardJudgment(topicID: "topic", pair: "a-b")
        try await Task.sleep(for: .milliseconds(720))
        XCTAssertTrue(drafts.flushAll())
        XCTAssertFalse(attempted)
    }

    @MainActor
    func testQuitFlushesBothTopicEditorsBeforeDebounce() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = WorkbenchModel(paths: WorkbenchPaths(environment: ["MKTHOT_PRIVATE_DIR": directory.path]))
        let pair = TopicPair(a: "a", b: "b", judgment: "原判断")
        let topic = Topic(id: "topic", title: "对照", question: "哪里不同？", caseIds: ["a","b"],
                          pairs: [pair], brainstormMarkdown: "", updatedAt: WorkbenchTime.now())
        XCTAssertTrue(model.saveTopic(topic))
        model.topicDrafts.update(topicID: topic.id, text: "脑暴") { text in
            model.saveTopicBrainstorm(text, topicID: topic.id)
        }
        model.topicDrafts.updateJudgment(topicID: topic.id, pair: pair.draftKey, text: "改过的判断") { text in
            model.saveJudgment(text, topicID: topic.id, pair: pair)
        }
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
        let saved = try XCTUnwrap(model.store.read().topics.first)
        XCTAssertEqual(saved.pairs.first?.judgment, "改过的判断")
        XCTAssertEqual(saved.brainstormMarkdown, "脑暴")
    }
}
