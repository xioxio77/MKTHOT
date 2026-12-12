import AppKit
import Foundation
import MKTHOTCore
import SwiftUI
import UniformTypeIdentifiers

enum WorkspaceTransferError: LocalizedError, Equatable {
    case noLegacyFiles
    case unsupportedLegacySelection(String)
    case duplicateLegacyFile(String)
    case unsafeBackupDestination(String)

    var errorDescription: String? {
        switch self {
        case .noLegacyFiles:
            "所选位置没有可迁移的 imports.json 或 records.json。"
        case .unsupportedLegacySelection(let name):
            "旧版迁移只接受包含这两个文件的目录，或直接选择 imports.json / records.json。当前选择：\(name)"
        case .duplicateLegacyFile(let name):
            "同一次迁移不能选择两份 \(name)。"
        case .unsafeBackupDestination(let path):
            "备份不能覆盖当前工作区、旧版原数据、个人原件或公开内容：\(path)"
        }
    }
}

struct LegacyFileSelection: Equatable {
    let importsURL: URL?
    let recordsURL: URL?

    static func resolve(_ urls: [URL], fileManager: FileManager = .default) throws -> Self {
        guard !urls.isEmpty else { throw WorkspaceTransferError.noLegacyFiles }

        var importsURL: URL?
        var recordsURL: URL?
        for rawURL in urls {
            let url = rawURL.standardizedFileURL
            guard url.isFileURL else {
                throw WorkspaceTransferError.unsupportedLegacySelection(rawURL.lastPathComponent)
            }
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
            if values.isDirectory == true {
                try acceptIfRegular(
                    url.appendingPathComponent("imports.json"), as: &importsURL,
                    fileManager: fileManager)
                try acceptIfRegular(
                    url.appendingPathComponent("records.json"), as: &recordsURL,
                    fileManager: fileManager)
            } else if values.isRegularFile == true {
                switch url.lastPathComponent {
                case "imports.json": try assign(url, to: &importsURL)
                case "records.json": try assign(url, to: &recordsURL)
                default: throw WorkspaceTransferError.unsupportedLegacySelection(url.lastPathComponent)
                }
            } else {
                throw WorkspaceTransferError.unsupportedLegacySelection(url.lastPathComponent)
            }
        }
        guard importsURL != nil || recordsURL != nil else {
            throw WorkspaceTransferError.noLegacyFiles
        }
        return Self(importsURL: importsURL, recordsURL: recordsURL)
    }

    private static func acceptIfRegular(
        _ candidate: URL,
        as destination: inout URL?,
        fileManager: FileManager
    ) throws {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: candidate.path, isDirectory: &isDirectory),
              !isDirectory.boolValue,
              (try candidate.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        else { return }
        try assign(candidate.standardizedFileURL, to: &destination)
    }

    private static func assign(_ url: URL, to destination: inout URL?) throws {
        guard destination == nil else {
            throw WorkspaceTransferError.duplicateLegacyFile(url.lastPathComponent)
        }
        destination = url
    }
}

struct WorkspaceTransferReport: Identifiable, Equatable {
    struct Group: Identifiable, Equatable {
        let title: String
        let rows: [String]
        var id: String { title }
    }

    let id = UUID()
    let title: String
    let summary: String
    let groups: [Group]

    static func legacy(_ reports: [LegacyImportReport]) -> Self {
        let articleCount = reports.reduce(0) { $0 + $1.importedArticleCount }
        let imageCount = reports.reduce(0) { $0 + $1.importedImageCount }
        let fileCount = reports.reduce(0) { $0 + $1.importedFileCount }
        let readCount = reports.reduce(0) { $0 + $1.importedReadIdCount }
        let mappedCount = reports.reduce(0) { $0 + $1.mappedRecordCount }
        let archivedCount = reports.reduce(0) { $0 + $1.archivedRecordGroupCount }
        let repeated = reports.filter(\.alreadyImported).map(\.source)
        let rows = reports.map { report in
            if report.alreadyImported { return "\(report.source) · 已迁移过，本次跳过" }
            return "\(report.source) · 文章 \(report.importedArticleCount)，图片 \(report.importedImageCount)，文件 \(report.importedFileCount)，已读 \(report.importedReadIdCount)，映射记录 \(report.mappedRecordCount)，留档组 \(report.archivedRecordGroupCount)"
        }
        let total = articleCount + imageCount + fileCount + readCount + mappedCount + archivedCount
        let repeatedText = repeated.isEmpty ? "" : "；\(repeated.count) 份输入已幂等跳过"
        return Self(
            title: "旧版数据迁移完成",
            summary: "共新增或映射 \(total) 项\(repeatedText)。旧文件保持原样。",
            groups: [.init(title: "逐文件结果", rows: rows)]
        )
    }

    static func backupExport(destination: URL) -> Self {
        Self(
            title: "全量备份已导出",
            summary: "私人工作区已写入用户选择的位置。",
            groups: [.init(title: "备份文件", rows: [destination.path])]
        )
    }

    static func backupRestore(_ report: BackupRestoreReport) -> Self {
        let imported = report.importedCounts.values.reduce(0, +)
        var groups: [Group] = [
            .init(
                title: "新增明细",
                rows: report.importedCounts.isEmpty
                    ? ["没有新增记录"]
                    : report.importedCounts.keys.sorted().map {
                        "\($0) · \(report.importedCounts[$0, default: 0])"
                    })
        ]
        if !report.conflicts.isEmpty {
            groups.append(.init(
                title: "冲突项（保留本机值）",
                rows: report.conflicts.map { "\($0.collection) · \($0.id)" }))
        }
        if !report.danglingLinks.isEmpty {
            groups.append(.init(
                title: "断链报告",
                rows: report.danglingLinks.map { "\($0.owner) → \($0.reference)" }))
        }
        return Self(
            title: "备份合并恢复完成",
            summary: "新增 \(imported) 项，冲突 \(report.conflicts.count) 项，断链 \(report.danglingLinks.count) 项。冲突未覆盖本机记录。",
            groups: groups
        )
    }
}

enum WorkspaceTransferAction {
    static func migrateLegacy(
        selection: LegacyFileSelection,
        into store: PrivateWorkspaceStore
    ) throws -> WorkspaceTransferReport {
        let reports = try LegacyImporter().importFiles(
            importsURL: selection.importsURL,
            recordsURL: selection.recordsURL,
            into: store)
        return .legacy(reports)
    }

    static func exportBackup(
        from store: PrivateWorkspaceStore,
        to destination: URL
    ) throws -> WorkspaceTransferReport {
        try validateBackupDestination(destination, store: store)
        try BackupManager.export(from: store, to: destination)
        return .backupExport(destination: destination)
    }

    static func restoreBackup(
        from source: URL,
        into store: PrivateWorkspaceStore
    ) throws -> WorkspaceTransferReport {
        .backupRestore(try BackupManager.restore(from: source, into: store))
    }

    static func validateBackupDestination(_ destination: URL, store: PrivateWorkspaceStore) throws {
        guard destination.isFileURL else {
            throw WorkspaceTransferError.unsafeBackupDestination(destination.absoluteString)
        }
        let target = resolvedDestination(destination)
        let repository = resolvedDestination(store.repositoryRoot)
        let privateDirectory = resolvedDestination(store.privateDirectory)
        let isInsideRepository = contains(target, in: repository)
        let isInsidePrivateDirectory = contains(target, in: privateDirectory)
        if sameFile(target, store.workspaceURL)
            || (isInsideRepository && !isInsidePrivateDirectory)
        {
            throw WorkspaceTransferError.unsafeBackupDestination(target.path)
        }

        let workspace = try store.read()
        let originals = workspace.originals.files.map(\.path)
            + workspace.originals.captures.map(\.path)
            + workspace.originals.images.compactMap(\.archive)
        if originals.contains(where: { sameFile(target, URL(fileURLWithPath: $0)) }) {
            throw WorkspaceTransferError.unsafeBackupDestination(target.path)
        }
    }

    private static func sameFile(_ lhs: URL, _ rhs: URL) -> Bool {
        resolvedDestination(lhs).path == resolvedDestination(rhs).path
    }

    private static func contains(_ target: URL, in directory: URL) -> Bool {
        let targetPath = resolvedDestination(target).path
        let directoryPath = resolvedDestination(directory).path
        return targetPath == directoryPath || targetPath.hasPrefix(directoryPath + "/")
    }

    /// `resolvingSymlinksInPath()` does not resolve a symlinked parent when the
    /// selected leaf does not exist yet. Resolve the nearest existing ancestor,
    /// then append the still-missing path components.
    private static func resolvedDestination(_ rawURL: URL) -> URL {
        var cursor = rawURL.standardizedFileURL
        var missingComponents: [String] = []
        while !FileManager.default.fileExists(atPath: cursor.path), cursor.path != "/" {
            missingComponents.append(cursor.lastPathComponent)
            cursor.deleteLastPathComponent()
        }
        var resolved = cursor.resolvingSymlinksInPath().standardizedFileURL
        for component in missingComponents.reversed() {
            resolved.appendPathComponent(component)
        }
        return resolved.standardizedFileURL
    }
}

@MainActor
enum WorkspaceTransferPanels {
    static func chooseLegacyFiles(repository: URL) -> LegacyFileSelection? {
        let panel = NSOpenPanel()
        panel.title = "迁移旧版工作站数据"
        panel.message = "可选择 docs/workstation-preview/.local 目录，或直接选择 imports.json 与 records.json。迁移只读取旧文件。"
        panel.prompt = "迁移"
        panel.allowedContentTypes = [.json]
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.showsHiddenFiles = true
        let suggested = repository
            .appendingPathComponent("docs/workstation-preview/.local", isDirectory: true)
        if (try? suggested.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            panel.directoryURL = suggested
        }
        guard panel.runModal() == .OK else { return nil }
        do {
            return try LegacyFileSelection.resolve(panel.urls)
        } catch {
            presentSelectionError(error)
            return nil
        }
    }

    static func chooseBackupDestination(now: Date = Date()) -> URL? {
        let panel = NSSavePanel()
        panel.title = "导出工作区备份"
        panel.message = "JSON 只保存工作区记录和原件索引，不含外部 DOCX、照片或视频文件本体。迁机前请另行备份这些原件，并将此 JSON 保存在可信的私人位置。"
        panel.prompt = "导出"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = backupFilename(now: now)
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseBackupSource() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "合并恢复备份"
        panel.message = "选择文件后可先查看新增数量及同 ID 差异。确认合并时只补入缺少的记录，冲突保留本机值。"
        panel.prompt = "查看预览"
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func confirmRestore(_ report: BackupRestoreReport) -> Bool {
        let alert = NSAlert()
        alert.messageText = "核对备份恢复预览"
        let added = report.importedCounts.values.reduce(0, +)
        alert.informativeText = "将新增 \(added) 项，同 ID 冲突 \(report.conflicts.count) 项。确认后保留本机冲突值。"
        if !report.conflicts.isEmpty {
            let text = NSTextView()
            text.isEditable = false
            text.isSelectable = true
            text.string = report.conflicts.map { conflict in
                (["\(conflict.collection) · \(conflict.id)"] + (conflict.differences ?? [])).joined(separator: "\n")
            }.joined(separator: "\n\n")
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 510, height: 240))
            scroll.hasVerticalScroller = true
            text.frame.size = scroll.contentSize
            text.autoresizingMask = [.width]
            text.textContainer?.widthTracksTextView = true
            scroll.documentView = text
            text.setAccessibilityLabel("本机与备份的冲突差异")
            alert.accessoryView = scroll
        }
        alert.addButton(withTitle: "确认合并")
        alert.addButton(withTitle: "取消")
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func backupFilename(now: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return "MKTHOT-工作台全量备份-\(formatter.string(from: now)).json"
    }

    private static func presentSelectionError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "无法读取旧版数据选择"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}

struct WorkspaceTransferReportView: View {
    @EnvironmentObject private var model: WorkbenchModel
    @Environment(\.dismiss) private var dismiss
    let report: WorkspaceTransferReport

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(report.title)
                    .font(model.titleFont(24).weight(.semibold))
                Spacer()
                Button("关闭", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .keyboardShortcut(.cancelAction)
            }
            Text(report.summary)
                .font(model.bodyFont())
                .foregroundStyle(model.palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(report.groups) { group in
                        VStack(alignment: .leading, spacing: 7) {
                            Text(group.title)
                                .font(model.bodyFont(13).weight(.semibold))
                            ForEach(Array(group.rows.enumerated()), id: \.offset) { _, row in
                                Text(row)
                                    .font(model.monoFont(11))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(22)
        .frame(minWidth: 420, idealWidth: 620, minHeight: 300, idealHeight: 480)
        .background(model.palette.canvas)
    }
}
