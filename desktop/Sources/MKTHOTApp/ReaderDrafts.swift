import Combine
import Foundation
import MKTHOTCore

struct ReaderNoteDraft: Codable, Equatable, Identifiable {
    let id: String
    let caseID: String
    let asset: String
    let revision: String?
    var text: String
    let pin: Pin?
    let withdrawn: Bool
}

struct ReaderBrainstormDraft: Codable, Equatable, Identifiable {
    let id: String
    var title: String
    var body: String
    let caseID: String
    let anchorAsset: String?
}

@MainActor
final class ReaderDrafts: ObservableObject {
    @Published private var notes: [ReaderNoteDraft] = []
    @Published private var ideas: [ReaderBrainstormDraft] = []
    var didEdit: (() -> Void)?

    func note(caseID: String, asset: String, noteID: String) -> ReaderNoteDraft? {
        notes.first { $0.caseID == caseID && $0.asset == asset && $0.id == noteID }
    }

    func prepare(note: FigureNote) {
        guard !notes.contains(where: { $0.id == note.id }) else { return }
        notes.append(ReaderNoteDraft(id: note.id, caseID: note.caseId, asset: note.asset,
                                     revision: note.caseRevision, text: note.text, pin: note.pin,
                                     withdrawn: note.withdrawn))
    }

    @discardableResult
    func createNote(caseID: String, asset: String, pin: Pin, revision: String? = nil) -> ReaderNoteDraft {
        let value = ReaderNoteDraft(id: UUID().uuidString, caseID: caseID, asset: asset,
                                    revision: revision, text: "", pin: pin, withdrawn: false)
        notes.append(value)
        didEdit?()
        return value
    }

    func notes(caseID: String, asset: String, revision: String? = nil) -> [ReaderNoteDraft] {
        notes.filter {
            $0.caseID == caseID && $0.asset == asset &&
            (revision == nil || $0.revision == nil || $0.revision == revision)
        }
    }

    func historicalNotes(caseID: String, currentRevision: String) -> [ReaderNoteDraft] {
        notes.filter { $0.caseID == caseID && $0.revision != nil && $0.revision != currentRevision }
    }

    func updateNote(caseID: String, asset: String, noteID: String, text: String) {
        guard let index = notes.firstIndex(where: { $0.caseID == caseID && $0.asset == asset && $0.id == noteID }),
              notes[index].text != text else { return }
        notes[index].text = text
        didEdit?()
    }

    func removeNote(caseID: String, asset: String, noteID: String) {
        notes.removeAll { $0.caseID == caseID && $0.asset == asset && $0.id == noteID }
        didEdit?()
    }

    func brainstorm(existing: Brainstorm?, caseID: String, anchorAsset: String?) -> ReaderBrainstormDraft {
        if let existing, let draft = brainstorm(id: existing.id) { return draft }
        let draft = ReaderBrainstormDraft(
            id: existing?.id ?? UUID().uuidString,
            title: existing?.title ?? "关于这个案例的随想",
            body: existing?.bodyMarkdown ?? "",
            caseID: caseID,
            anchorAsset: existing == nil ? anchorAsset : nil
        )
        ideas.append(draft)
        return draft
    }

    func brainstorm(id: String) -> ReaderBrainstormDraft? {
        ideas.first { $0.id == id }
    }

    func brainstorms(caseID: String) -> [ReaderBrainstormDraft] {
        ideas.filter { $0.caseID == caseID }
    }

    func updateBrainstorm(id: String, title: String? = nil, body: String? = nil) {
        guard let index = ideas.firstIndex(where: { $0.id == id }) else { return }
        var draft = ideas[index]
        if let title { draft.title = title }
        if let body { draft.body = body }
        guard draft != ideas[index] else { return }
        ideas[index] = draft
        didEdit?()
    }

    func removeBrainstorm(id: String) {
        ideas.removeAll { $0.id == id }
        didEdit?()
    }

    // The contract has one optional String. Keep all unsaved edits together without
    // promoting drafts to saved annotations, even when switching cases or revisions.
    private struct Archive: Codable {
        let notes: [ReaderNoteDraft]
        let ideas: [ReaderBrainstormDraft]
    }
    private static let prefix = "mkthot-reader-drafts-1\n"

    func encoded(in workspace: PrivateWorkspace) throws -> String? {
        let pendingNotes = notes.filter { draft in
            !workspace.figureNotes.contains { $0.id == draft.id && $0.text == draft.text && $0.pin == draft.pin }
        }
        let pendingIdeas = ideas.filter { draft in
            if let saved = workspace.brainstorms.first(where: { $0.id == draft.id }) {
                return saved.title != draft.title || saved.bodyMarkdown != draft.body
            }
            return !draft.body.isEmpty || draft.title != "关于这个案例的随想"
        }
        guard !pendingNotes.isEmpty || !pendingIdeas.isEmpty else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(Archive(notes: pendingNotes, ideas: pendingIdeas))
        return Self.prefix + String(decoding: data, as: UTF8.self)
    }

    func restore(from session: LastSession?) {
        guard let session, let text = session.draft, !text.isEmpty else { return }
        if text.hasPrefix(Self.prefix),
           let archive = try? JSONDecoder().decode(Archive.self, from: Data(text.dropFirst(Self.prefix.count).utf8)) {
            notes = archive.notes
            ideas = archive.ideas
        } else {
            // Older producers wrote plain text without an editor or pin identifier.
            ideas = [ReaderBrainstormDraft(id: UUID().uuidString, title: "上次未提交的草稿",
                                           body: text, caseID: session.caseId, anchorAsset: session.asset)]
        }
    }
}
