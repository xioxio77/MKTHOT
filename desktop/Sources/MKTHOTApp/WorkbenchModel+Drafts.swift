import AppKit
import Combine
import MKTHOTCore

extension WorkbenchModel {
    func observeDrafts() {
        readerDrafts.didEdit = { [weak self] in
            self?.draftSave?.cancel()
            self?.draftSave = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
                self?.flushReaderDrafts()
            }
        }
        // AppKit posts this on the main thread. Never defer the final write to a Task.
        terminationObserver = NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.flushPendingChanges() }
    }

    func flushPendingChanges() {
        flushTopicEdits()
        flushReaderDrafts()
    }

    func flushReaderDrafts() {
        draftSave?.cancel()
        draftSave = nil
        guard var session = workspace.lastSession else { return }
        do {
            let text = try readerDrafts.encoded(in: workspace)
            guard text != session.draft else { return }
            session.draft = text
            mutate { try store.saveSession(session) }
        } catch {
            errorMessage = "未能保存阅读草稿。\n\(error.localizedDescription)"
        }
    }

    func discardNote(caseID: String, asset: String, noteID: String) {
        readerDrafts.removeNote(caseID: caseID, asset: asset, noteID: noteID)
        if focusedNoteID == noteID { focusedNoteID = nil }
        flushReaderDrafts()
    }

    func discardBrainstorm(id: String) {
        readerDrafts.removeBrainstorm(id: id)
        if focusedBrainstormID == id { focusedBrainstormID = nil }
        flushReaderDrafts()
    }
}
