import Darwin
import Foundation

public enum PrivateWorkspaceStoreError: Error, Equatable, Sendable {
    case figureNoteNotFound(String)
    case textHighlightNotFound(String)
    case brainstormNotFound(String)
    case immutableAnchorChanged(String)
    case immutableAgentRoundSnapshot(String)
    case duplicateCaseID(String)
    case cannotAcquireLock(Int32)
    case unsafeDirectory(String)
}

/// Serializes every read-modify-write transaction so concurrent callers cannot
/// overwrite each other's changes.
public final class PrivateWorkspaceStore: @unchecked Sendable {
    public let repositoryRoot: URL
    public let privateDirectory: URL
    public let workspaceURL: URL

    private let lock = NSLock()
    private let usesDefaultPrivateDirectory: Bool

    public init(repositoryRoot: URL, privateDirectory: URL? = nil) {
        self.repositoryRoot = repositoryRoot
        let defaultDirectory =
            repositoryRoot.appendingPathComponent("app", isDirectory: true)
                .appendingPathComponent("var", isDirectory: true)
                .appendingPathComponent("workbench-private", isDirectory: true)
        self.privateDirectory = (privateDirectory ?? defaultDirectory).standardizedFileURL
        self.workspaceURL = self.privateDirectory.appendingPathComponent("workspace.json")
        self.usesDefaultPrivateDirectory = privateDirectory == nil
    }

    public func read() throws -> PrivateWorkspace {
        lock.lock()
        defer { lock.unlock() }
        return try withProcessLock(operation: LOCK_SH) { try readWithoutLock() }
    }

    func transaction(_ change: (inout PrivateWorkspace) throws -> Void) throws {
        lock.lock()
        defer { lock.unlock() }

        try withProcessLock(operation: LOCK_EX) {
            var workspace = try readWithoutLock()
            let original = workspace
            try change(&workspace)
            try workspace.validate()
            guard workspace != original else { return }
            try AtomicJSONStore.write(workspace, to: workspaceURL)
        }
    }

    public func editOriginals(_ change: (inout OriginalIndex) throws -> Void) throws {
        try transaction { workspace in
            try change(&workspace.originals)
        }
    }

    public func setRead(_ read: Bool, recordID: String) throws {
        try transaction { workspace in
            if read {
                if !workspace.readIds.contains(recordID) {
                    workspace.readIds.append(recordID)
                }
            } else {
                workspace.readIds.removeAll { $0 == recordID }
            }
        }
    }

    public func saveSession(_ session: LastSession?, markRead: Bool = false) throws {
        try transaction { workspace in
            workspace.lastSession = session
            guard markRead, let caseID = session?.caseId,
                !workspace.readIds.contains(caseID)
            else { return }
            workspace.readIds.append(caseID)
        }
    }

    public func saveReadingSection(_ index: Int?, caseID: String, revision: String) throws {
        try transaction { workspace in
            guard workspace.lastSession?.caseId == caseID,
                workspace.lastSession?.caseRevision == revision else { return }
            workspace.lastSession?.sectionIndex = index
            workspace.lastSession?.paragraphIndex = nil
        }
    }

    public func upsertFigureNote(_ note: FigureNote) throws {
        try transaction { workspace in
            guard let index = workspace.figureNotes.firstIndex(where: { $0.id == note.id }) else {
                workspace.figureNotes.append(note)
                return
            }
            let previous = workspace.figureNotes[index]
            guard previous.caseId == note.caseId,
                previous.caseRevision == note.caseRevision,
                previous.asset == note.asset
            else {
                throw PrivateWorkspaceStoreError.immutableAnchorChanged(note.id)
            }
            let changed =
                previous.text != note.text
                || previous.pin != note.pin
                || previous.withdrawn != note.withdrawn
            guard changed else { return }
            var revised = note
            revised.editHistory = previous.editHistory + [Self.edit(from: previous)]
            workspace.figureNotes[index] = revised
        }
    }

    public func withdrawFigureNote(id: String, updatedAt: String = WorkbenchTime.now()) throws {
        try setFigureNoteWithdrawal(id: id, withdrawn: true, updatedAt: updatedAt)
    }

    public func restoreFigureNote(id: String, updatedAt: String = WorkbenchTime.now()) throws {
        try setFigureNoteWithdrawal(id: id, withdrawn: false, updatedAt: updatedAt)
    }

    public func deleteFigureNote(id: String) throws {
        try transaction { $0.figureNotes.removeAll { $0.id == id } }
    }

    public func upsertTextHighlight(_ highlight: TextHighlight) throws {
        try transaction { workspace in
            guard let index = workspace.textHighlights.firstIndex(where: { $0.id == highlight.id }) else {
                workspace.textHighlights.append(highlight)
                return
            }
            let previous = workspace.textHighlights[index]
            guard previous.caseId == highlight.caseId,
                previous.caseRevision == highlight.caseRevision,
                previous.sectionIndex == highlight.sectionIndex,
                previous.quote == highlight.quote,
                previous.occurrence == highlight.occurrence
            else {
                throw PrivateWorkspaceStoreError.immutableAnchorChanged(highlight.id)
            }
            let changed =
                previous.comment != highlight.comment
                || previous.linkedAsset != highlight.linkedAsset
                || previous.withdrawn != highlight.withdrawn
            guard changed else { return }
            var revised = highlight
            revised.editHistory = previous.editHistory + [Self.edit(from: previous)]
            workspace.textHighlights[index] = revised
        }
    }

    public func withdrawTextHighlight(id: String, updatedAt: String = WorkbenchTime.now()) throws {
        try setTextHighlightWithdrawal(id: id, withdrawn: true, updatedAt: updatedAt)
    }

    public func restoreTextHighlight(id: String, updatedAt: String = WorkbenchTime.now()) throws {
        try setTextHighlightWithdrawal(id: id, withdrawn: false, updatedAt: updatedAt)
    }

    public func deleteTextHighlight(id: String) throws {
        try transaction { $0.textHighlights.removeAll { $0.id == id } }
    }

    public func upsertBrainstorm(_ value: Brainstorm) throws {
        try transaction { workspace in
            guard let index = workspace.brainstorms.firstIndex(where: { $0.id == value.id }) else {
                workspace.brainstorms.append(value)
                return
            }
            let previous = workspace.brainstorms[index]
            let changed = previous.title != value.title
                || previous.bodyMarkdown != value.bodyMarkdown
                || previous.caseIds != value.caseIds
                || previous.assets != value.assets
                || previous.collectedItemIds != value.collectedItemIds
                || previous.withdrawn != value.withdrawn
            guard changed else { return }
            var revised = value
            revised.editHistory = previous.editHistory + [
                BrainstormEdit(
                    title: previous.title,
                    bodyMarkdown: previous.bodyMarkdown,
                    withdrawn: previous.withdrawn,
                    updatedAt: previous.updatedAt)
            ]
            workspace.brainstorms[index] = revised
        }
    }

    public func withdrawBrainstorm(id: String, updatedAt: String = WorkbenchTime.now()) throws {
        try setBrainstormWithdrawal(id: id, withdrawn: true, updatedAt: updatedAt)
    }

    public func restoreBrainstorm(id: String, updatedAt: String = WorkbenchTime.now()) throws {
        try setBrainstormWithdrawal(id: id, withdrawn: false, updatedAt: updatedAt)
    }

    public func deleteBrainstorm(id: String) throws {
        try transaction { $0.brainstorms.removeAll { $0.id == id } }
    }

    public func upsertTopic(_ value: Topic) throws {
        try transaction { Self.upsert(value, in: &$0.topics) }
    }

    public func deleteTopic(id: String) throws {
        try transaction { $0.topics.removeAll { $0.id == id } }
    }

    public func upsertAgentRound(_ value: AgentRound) throws {
        try transaction { workspace in
            guard let index = workspace.agentRounds.firstIndex(where: { $0.id == value.id }) else {
                workspace.agentRounds.append(value)
                return
            }
            guard workspace.agentRounds[index].exportedMarkdown == value.exportedMarkdown else {
                throw PrivateWorkspaceStoreError.immutableAgentRoundSnapshot(value.id)
            }
            workspace.agentRounds[index] = value
        }
    }

    public func deleteAgentRound(id: String) throws {
        try transaction { $0.agentRounds.removeAll { $0.id == id } }
    }

    public func upsertObsidianCandidate(_ value: ObsidianCandidate) throws {
        try transaction { Self.upsert(value, in: &$0.obsidianCandidates) }
    }

    public func deleteObsidianCandidate(id: String) throws {
        try transaction { $0.obsidianCandidates.removeAll { $0.id == id } }
    }

    /// Reconciles the selected cases and retains the exact prior record before a
    /// case is revised or removed from the selection.
    func synchronizeCatalog(_ cases: [ResearchCase], capturedAt: String = WorkbenchTime.now()) throws {
        try transaction { workspace in
            var replacements: [String: ResearchCase] = [:]
            for item in cases {
                guard replacements.updateValue(item, forKey: item.id) == nil else {
                    throw PrivateWorkspaceStoreError.duplicateCaseID(item.id)
                }
            }
            for previous in workspace.catalog {
                let reason: SnapshotReason?
                if let replacement = replacements[previous.id] {
                    reason = replacement == previous ? nil : .revised
                } else {
                    reason = .removed
                }
                guard let reason else { continue }
                let alreadyCaptured = workspace.snapshots.contains {
                    $0.record == previous && $0.reason == reason
                }
                if !alreadyCaptured {
                    workspace.snapshots.append(
                        CaseSnapshot(
                            id: UUID().uuidString,
                            record: previous,
                            reason: reason,
                            capturedAt: capturedAt
                        ))
                }
            }
            workspace.catalog = cases
        }
    }

    public func refreshCatalog(capturedAt: String = WorkbenchTime.now()) throws {
        let directory =
            repositoryRoot
            .appendingPathComponent("app", isDirectory: true)
            .appendingPathComponent("content", isDirectory: true)
            .appendingPathComponent("research-cases", isDirectory: true)
        try synchronizeCatalog(
            CaseRepository(directoryURL: directory).loadCases(),
            capturedAt: capturedAt
        )
    }

    func preparedExportDirectory() throws -> URL {
        try preparePrivateDirectory()
        let exports = privateDirectory.appendingPathComponent("exports", isDirectory: true)
        try ensureDirectoryExistsWithoutSymlink(exports)
        return exports
    }

    private func readWithoutLock() throws -> PrivateWorkspace {
        guard FileManager.default.fileExists(atPath: workspaceURL.path) else {
            return PrivateWorkspace()
        }
        try AtomicJSONStore.validatePrivatePermissions(at: workspaceURL)
        let workspace = try AtomicJSONStore.read(PrivateWorkspace.self, from: workspaceURL)
        try workspace.validate()
        return workspace
    }

    private func withProcessLock<T>(operation: Int32, body: () throws -> T) throws -> T {
        try preparePrivateDirectory()
        let lockURL = privateDirectory.appendingPathComponent(".workspace.lock")
        let descriptor = lockURL.path.withCString {
            open($0, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
        }
        guard descriptor >= 0 else {
            throw PrivateWorkspaceStoreError.cannotAcquireLock(errno)
        }
        defer { close(descriptor) }
        guard fchmod(descriptor, mode_t(0o600)) == 0,
            flock(descriptor, operation) == 0
        else {
            throw PrivateWorkspaceStoreError.cannotAcquireLock(errno)
        }
        defer { flock(descriptor, LOCK_UN) }
        return try body()
    }

    private func preparePrivateDirectory() throws {
        guard usesDefaultPrivateDirectory else {
            do {
                try FileManager.default.createDirectory(
                    at: privateDirectory,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700])
            } catch {
                throw PrivateWorkspaceStoreError.unsafeDirectory(privateDirectory.path)
            }
            try ensureDirectoryExistsWithoutSymlink(privateDirectory)
            return
        }
        try FileManager.default.createDirectory(
            at: repositoryRoot,
            withIntermediateDirectories: true
        )
        let app = repositoryRoot.appendingPathComponent("app", isDirectory: true)
        let variable = app.appendingPathComponent("var", isDirectory: true)
        try ensureDirectoryExistsWithoutSymlink(app)
        try ensureDirectoryExistsWithoutSymlink(variable)
        try ensureDirectoryExistsWithoutSymlink(privateDirectory)
    }

    private func setBrainstormWithdrawal(id: String, withdrawn: Bool, updatedAt: String) throws {
        try transaction { workspace in
            guard let index = workspace.brainstorms.firstIndex(where: { $0.id == id }) else {
                throw PrivateWorkspaceStoreError.brainstormNotFound(id)
            }
            let previous = workspace.brainstorms[index]
            guard previous.withdrawn != withdrawn else { return }
            var revised = previous
            revised.withdrawn = withdrawn
            revised.updatedAt = updatedAt
            revised.editHistory.append(
                BrainstormEdit(
                    title: previous.title,
                    bodyMarkdown: previous.bodyMarkdown,
                    withdrawn: previous.withdrawn,
                    updatedAt: previous.updatedAt))
            workspace.brainstorms[index] = revised
        }
    }

    private func ensureDirectoryExistsWithoutSymlink(_ url: URL) throws {
        var metadata = stat()
        let status = url.path.withCString { lstat($0, &metadata) }
        if status == 0 {
            guard metadata.st_mode & S_IFMT == S_IFDIR else {
                throw PrivateWorkspaceStoreError.unsafeDirectory(url.path)
            }
            return
        }
        guard errno == ENOENT else {
            throw PrivateWorkspaceStoreError.unsafeDirectory(url.path)
        }
        do {
            try FileManager.default.createDirectory(
                at: url,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            // A concurrent store may have created this exact directory after
            // the lstat above. Accept only the resulting real directory.
            var racedMetadata = stat()
            guard url.path.withCString({ lstat($0, &racedMetadata) }) == 0,
                racedMetadata.st_mode & S_IFMT == S_IFDIR
            else {
                throw PrivateWorkspaceStoreError.unsafeDirectory(url.path)
            }
            return
        }
        var createdMetadata = stat()
        guard url.path.withCString({ lstat($0, &createdMetadata) }) == 0,
            createdMetadata.st_mode & S_IFMT == S_IFDIR
        else {
            throw PrivateWorkspaceStoreError.unsafeDirectory(url.path)
        }
    }

    private func setFigureNoteWithdrawal(id: String, withdrawn: Bool, updatedAt: String) throws {
        try transaction { workspace in
            guard let index = workspace.figureNotes.firstIndex(where: { $0.id == id }) else {
                throw PrivateWorkspaceStoreError.figureNoteNotFound(id)
            }
            guard workspace.figureNotes[index].withdrawn != withdrawn else { return }
            let previous = workspace.figureNotes[index]
            workspace.figureNotes[index].editHistory.append(Self.edit(from: previous))
            workspace.figureNotes[index].withdrawn = withdrawn
            workspace.figureNotes[index].updatedAt = updatedAt
        }
    }

    private func setTextHighlightWithdrawal(id: String, withdrawn: Bool, updatedAt: String) throws {
        try transaction { workspace in
            guard let index = workspace.textHighlights.firstIndex(where: { $0.id == id }) else {
                throw PrivateWorkspaceStoreError.textHighlightNotFound(id)
            }
            guard workspace.textHighlights[index].withdrawn != withdrawn else { return }
            let previous = workspace.textHighlights[index]
            workspace.textHighlights[index].editHistory.append(Self.edit(from: previous))
            workspace.textHighlights[index].withdrawn = withdrawn
            workspace.textHighlights[index].updatedAt = updatedAt
        }
    }

    private static func edit(from note: FigureNote) -> NoteEdit {
        NoteEdit(
            text: note.text,
            withdrawn: note.withdrawn,
            updatedAt: note.updatedAt,
            pin: note.pin
        )
    }

    private static func edit(from highlight: TextHighlight) -> NoteEdit {
        NoteEdit(
            text: highlight.comment,
            withdrawn: highlight.withdrawn,
            updatedAt: highlight.updatedAt,
            linkedAsset: highlight.linkedAsset
        )
    }

    private static func upsert<Value: Identifiable & Equatable>(_ value: Value, in values: inout [Value])
    where Value.ID == String {
        if let index = values.firstIndex(where: { $0.id == value.id }) {
            values[index] = value
        } else {
            values.append(value)
        }
    }
}
