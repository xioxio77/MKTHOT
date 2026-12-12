import Foundation
import MKTHOTCore

@MainActor
extension WorkbenchModel {
    func migrateLegacyData() {
        guard let selection = WorkspaceTransferPanels.chooseLegacyFiles(repository: paths.repository) else {
            return
        }
        migrateLegacyData(selection: selection)
    }

    func migrateLegacyData(urls: [URL]) {
        do {
            migrateLegacyData(selection: try LegacyFileSelection.resolve(urls))
        } catch {
            errorMessage = "旧版数据迁移未完成。\n\(error.localizedDescription)"
        }
    }

    func exportFullBackup() {
        guard let destination = WorkspaceTransferPanels.chooseBackupDestination() else { return }
        exportFullBackup(to: destination)
    }

    func exportFullBackup(to destination: URL) {
        flushPendingChanges()
        var report: WorkspaceTransferReport?
        guard mutate({
            report = try WorkspaceTransferAction.exportBackup(from: store, to: destination)
        }) else { return }
        transferReport = report
    }

    func restoreFullBackup() {
        guard let source = WorkspaceTransferPanels.chooseBackupSource() else { return }
        restoreFullBackup(from: source, confirm: WorkspaceTransferPanels.confirmRestore)
    }

    func restoreFullBackup(from source: URL, confirm: @MainActor (BackupRestoreReport) -> Bool) {
        flushPendingChanges()
        let previous = workspace.lastSession
        let preview: BackupRestorePreview
        do {
            preview = try BackupManager.preview(from: source, into: store)
        } catch {
            errorMessage = "无法预览备份。\n\(error)"
            return
        }
        guard confirm(preview.report) else { return }
        guard mutate({ try BackupManager.restore(preview, into: store) }) else { return }
        if previous == nil { readerDrafts.restore(from: workspace.lastSession) }
        transferReport = .backupRestore(preview.report)
    }

    private func migrateLegacyData(selection: LegacyFileSelection) {
        var report: WorkspaceTransferReport?
        guard mutate({
            report = try WorkspaceTransferAction.migrateLegacy(selection: selection, into: store)
        }) else { return }
        transferReport = report
    }
}
