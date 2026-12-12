import AppKit
import Combine
import MKTHOTCore
import SwiftUI
import UniformTypeIdentifiers

enum Station: String, CaseIterable {
    case desk = "01 桌面"
    case reader = "02 单案"
    case topics = "03 专题"

    var shortcut: KeyEquivalent {
        switch self {
        case .desk: "1"
        case .reader: "2"
        case .topics: "3"
        }
    }
}

enum ReaderTab: String, CaseIterable {
    case article = "深研正文"
    case notes = "批注"
    case brainstorm = "脑暴随想"
    case sources = "出处"
}

struct WorkbenchPaths {
    let repository: URL
    let privateDirectory: URL?

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        let sourceRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let savedRoot = UserDefaults.standard.string(forKey: "MKTHOTSelectedRepositoryRoot")
        let bundledRoot = Bundle.main.object(forInfoDictionaryKey: "MKTHOTRepositoryRoot") as? String
        repository = URL(fileURLWithPath: environment["MKTHOT_REPOSITORY_ROOT"] ?? savedRoot ?? bundledRoot ?? sourceRoot.path,
                         isDirectory: true).standardizedFileURL
        privateDirectory = environment["MKTHOT_PRIVATE_DIR"].flatMap {
            $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL
        }
    }

    /// V2 stores bare asset names in research-cases/materials. Older layouts remain readable.
    func imageURL(asset: String) -> URL? {
        let path = asset.removingPercentEncoding ?? asset
        let components = path.split(separator: "/")
        guard !components.isEmpty, !path.contains("://") else { return nil }
        let content = repository.appendingPathComponent("app/content", isDirectory: true)
        let library = content.appendingPathComponent("research-cases", isDirectory: true)
        let materials = library.appendingPathComponent("materials", isDirectory: true)
        let privateImages = content.appendingPathComponent("private-case-visuals", isDirectory: true)
        let publicImages = repository.appendingPathComponent("app/public/assets", isDirectory: true)
        let permitted = [library, privateImages, publicImages].map { $0.resolvingSymlinksInPath().standardizedFileURL.path + "/" }
        var locations: [URL]
        if path.hasPrefix("/__local/materials/") {
            let filename = String(path.dropFirst("/__local/materials/".count))
            guard filename == URL(fileURLWithPath: filename).lastPathComponent else { return nil }
            locations = [materials.appendingPathComponent(filename)]
        } else if path.hasPrefix("app/") {
            locations = [repository.appendingPathComponent(path)]
        } else if path.hasPrefix("/") {
            locations = [URL(fileURLWithPath: path), library.appendingPathComponent(components.joined(separator: "/"))]
        } else {
            locations = [materials.appendingPathComponent(path),
                         library.appendingPathComponent(path), library.appendingPathComponent("assets/" + path),
                         content.appendingPathComponent(path), repository.appendingPathComponent("app/" + path),
                         privateImages.appendingPathComponent(path), publicImages.appendingPathComponent(path)]
        }
        for location in locations {
            let resolved = location.standardizedFileURL.resolvingSymlinksInPath()
            guard permitted.contains(where: { resolved.path.hasPrefix($0) }) else { continue }
            if (try? resolved.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { return resolved }
        }
        return nil
    }
}

@MainActor
final class WorkbenchModel: ObservableObject {
    @Published private(set) var workspace = PrivateWorkspace()
    @Published private(set) var cases: [ResearchCase] = []
    @Published private(set) var station = Station.desk
    @Published private(set) var selectedCaseID: String?
    @Published private(set) var selectedAsset: String?
    @Published var selectedTopicID: String?
    @Published var readerTab = ReaderTab.article
    @Published var inDarkroom = false
    @Published var focusedNoteID: String?
    @Published var focusedCollectedItemID: String?
    @Published var focusedBrainstormID: String?
    @Published var focusedSourceID: String?
    @Published var focusedHighlightID: String?
    @Published var articleJumpRequest = UUID()
    @Published var showSearch = false
    @Published var showCandidateLibrary = false
    @Published var showAgentHistory = false
    @Published var detachedIdea: Brainstorm?
    @Published var errorMessage: String?
    @Published private(set) var loadError: String?
    @Published private(set) var catalogReady = false
    @Published private(set) var isLoadingCatalog = false
    @Published var importMessage: String?
    @Published var transferReport: WorkspaceTransferReport?
    @Published var isDark: Bool { didSet { defaults.set(isDark, forKey: "darkroom") } }
    @Published var typeStep: Int { didSet { defaults.set(typeStep, forKey: "typeStep") } }

    private(set) var paths: WorkbenchPaths
    private(set) var store: PrivateWorkspaceStore
    let readerDrafts = ReaderDrafts()
    let topicDrafts = TopicDrafts()
    var draftSave: Task<Void, Never>?
    var terminationObserver: AnyCancellable?
    @Published private(set) var artworkGeneration = UUID()
    private let defaults: UserDefaults
    private var imageURLs: [String: URL?] = [:]

    init(paths: WorkbenchPaths = WorkbenchPaths(), defaults: UserDefaults = .standard, autoLoad: Bool = true) {
        self.paths = paths
        self.defaults = defaults
        isDark = defaults.bool(forKey: "darkroom")
        typeStep = min(4, max(-2, defaults.integer(forKey: "typeStep")))
        store = PrivateWorkspaceStore(repositoryRoot: paths.repository, privateDirectory: paths.privateDirectory)
        if autoLoad { load() }
        observeDrafts()
    }

    var selectedCase: ResearchCase? { cases.first { $0.id == selectedCaseID } }
    var palette: PaperPalette { PaperPalette(dark: isDark) }
    func bodyFont(_ size: CGFloat = 14) -> Font { .custom("PingFang SC", size: size + CGFloat(typeStep)) }
    func titleFont(_ size: CGFloat) -> Font { .custom("Songti SC", size: size + CGFloat(typeStep)) }
    func monoFont(_ size: CGFloat = 11) -> Font { .system(size: size + CGFloat(typeStep), design: .monospaced) }

    func imageURL(asset: String) -> URL? {
        if let cached = imageURLs[asset] { return cached }
        let url = paths.imageURL(asset: asset)
        imageURLs[asset] = url
        return url
    }

    func chooseRepositoryDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择 MKTHOT 仓库根目录"
        panel.message = "请选择包含 app/content/research-cases/index.json 的仓库目录。"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        defaults.set(folder.path, forKey: "MKTHOTSelectedRepositoryRoot")
        paths = WorkbenchPaths(environment: ["MKTHOT_REPOSITORY_ROOT": folder.path])
        store = PrivateWorkspaceStore(repositoryRoot: paths.repository, privateDirectory: paths.privateDirectory)
        catalogReady = false
        Task { await loadCatalogAfterLaunch() }
    }

    func importLocalArtwork(for reference: VisualReference) {
        let asset = reference.asset
        guard !asset.isEmpty, !asset.contains("/"), !asset.contains("..") else { return }
        let panel = NSOpenPanel()
        panel.title = "导入本地研读原图（\(asset)）"
        panel.message = "选择的图片将仅保存在你本机的 app/content/research-cases/materials/\(asset)（已被 .gitignore 忽略）。"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.png, .jpeg, .webP]
        guard panel.runModal() == .OK, let picked = panel.url else { return }
        let materialsDir = paths.repository.appendingPathComponent("app/content/research-cases/materials", isDirectory: true)
        let destination = materialsDir.appendingPathComponent(asset)
        do {
            try FileManager.default.createDirectory(at: materialsDir, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: picked, to: destination)
            imageURLs.removeAll()
            ArtworkCache.clear()
            artworkGeneration = UUID()
            importMessage = "已将本地原图保存至 materials/\(asset)（仅本机可见）"
        } catch {
            errorMessage = "未能导入本地原图：\(error.localizedDescription)"
        }
    }

    func reloadCatalog() {
        flushPendingChanges()
        load()
    }

    func load() {
        applyCatalog(Result { try Self.readCatalog(from: store) })
    }

    /// The window can render its loading and retry states while the catalog and private JSON are read.
    func loadCatalogAfterLaunch() async {
        guard !catalogReady, !isLoadingCatalog else { return }
        isLoadingCatalog = true
        loadError = nil
        defer { isLoadingCatalog = false }
        let result = await Task.detached(priority: .userInitiated) { [store] in
            Result { try Self.readCatalog(from: store) }
        }.value
        applyCatalog(result)
    }

    private nonisolated static func readCatalog(from store: PrivateWorkspaceStore) throws -> PrivateWorkspace {
        try store.refreshCatalog()
        return try store.read()
    }

    private func applyCatalog(_ result: Result<PrivateWorkspace, Error>) {
        switch result {
        case .success(let loaded):
            let previous = selectedCase
            let firstRead = workspace.lastSession == nil
            workspace = loaded
            catalogReady = true
            if firstRead { readerDrafts.restore(from: workspace.lastSession) }
            cases = workspace.catalog
            imageURLs.removeAll()
            ArtworkCache.clear()
            artworkGeneration = UUID()
            loadError = nil
            if let session = workspace.lastSession, let item = cases.first(where: { $0.id == session.caseId }) {
                selectedCaseID = item.id
                selectedAsset = validAsset(session.asset, in: item)
            } else {
                selectedCaseID = cases.first?.id
                selectedAsset = cases.first?.visualReferences.first?.asset
            }
            if selectedAsset == nil { inDarkroom = false }
            if let previous, previous != selectedCase {
                focusedCollectedItemID = nil
                focusedNoteID = nil
                focusedHighlightID = nil
                focusedBrainstormID = nil
                focusedSourceID = nil
                if station == .reader, let item = selectedCase { rememberPosition(in: item) }
            }
        case .failure(let error):
            catalogReady = false
            inDarkroom = false
            loadError = "工作台未能读取案例或私人记录。\n" + String(describing: error)
        }
    }

    func navigate(_ destination: Station) {
        if destination == .reader, let id = selectedCaseID {
            if station != .reader { enterCase(id, asset: selectedAsset) }
        } else {
            station = destination
        }
    }

    func resume() {
        if let session = workspace.lastSession {
            selectCase(session.caseId, asset: session.asset)
        } else if let first = cases.first {
            selectCase(first.id)
        }
    }

    func selectCase(_ id: String, asset: String? = nil) {
        readerTab = .article
        enterCase(id, asset: asset)
    }

    private func enterCase(_ id: String, asset: String?) {
        guard let item = cases.first(where: { $0.id == id }) else { return }
        if item.visualReferences.isEmpty { inDarkroom = false }
        focusedCollectedItemID = nil
        selectedCaseID = id
        selectedAsset = validAsset(asset, in: item)
        focusedNoteID = nil
        focusedBrainstormID = nil
        focusedSourceID = nil
        focusedHighlightID = nil
        station = .reader
        rememberPosition(in: item)
    }

    func selectAsset(_ asset: String) {
        guard let item = selectedCase, item.visualReferences.contains(where: { $0.asset == asset }),
              asset != selectedAsset else { return }
        selectedAsset = asset
        focusedNoteID = nil
        rememberPosition(in: item)
    }

    private func validAsset(_ asset: String?, in item: ResearchCase) -> String? {
        if item.visualReferences.contains(where: { $0.asset == asset }) { return asset }
        return item.visualReferences.first?.asset
    }

    private func rememberPosition(in item: ResearchCase) {
        mutate {
            let revision = try item.anchorRevision()
            var session = workspace.lastSession.flatMap {
                $0.caseId == item.id && $0.caseRevision == revision ? $0 : nil
            } ?? LastSession(caseId: item.id, caseRevision: revision)
            session.draft = try readerDrafts.encoded(in: workspace)
            session.asset = selectedAsset
            session.figureNumber = item.visualReferences.firstIndex(where: { $0.asset == selectedAsset }).map { $0 + 1 }
            try store.saveSession(session, markRead: true)
        }
    }

    func openTopic(_ id: String?) {
        selectedTopicID = id
        station = .topics
    }

    func rememberSection(_ index: Int?, in item: ResearchCase) {
        guard let session = workspace.lastSession, session.caseId == item.id,
              session.sectionIndex != index, index.map(item.sections.indices.contains) ?? true else { return }
        mutate { try store.saveReadingSection(index, caseID: item.id, revision: item.anchorRevision()) }
    }

    func openBrainstorm(_ idea: Brainstorm) {
        guard let item = cases.first(where: { idea.caseIds.contains($0.id) }) else {
            detachedIdea = idea
            return
        }
        selectCase(item.id, asset: idea.assets.first(where: { asset in item.visualReferences.contains { $0.asset == asset } }))
        _ = readerDrafts.brainstorm(existing: idea, caseID: item.id, anchorAsset: nil)
        readerTab = .brainstorm
        focusedBrainstormID = idea.id
    }

    @discardableResult
    func saveNote(_ note: FigureNote) -> Bool {
        guard mutate({ try store.upsertFigureNote(note) }) else { return false }
        flushReaderDrafts()
        return true
    }

    @discardableResult
    func setWithdrawn(_ withdrawn: Bool, noteID: String) -> Bool {
        mutate {
            if withdrawn { try store.withdrawFigureNote(id: noteID) }
            else { try store.restoreFigureNote(id: noteID) }
        }
    }

    @discardableResult
    func saveBrainstorm(_ idea: Brainstorm) -> Bool {
        guard mutate({ try store.upsertBrainstorm(idea) }) else { return false }
        flushReaderDrafts()
        return true
    }

    func importMobilePackage() {
        let panel = NSOpenPanel()
        panel.title = "导入手机包"
        panel.prompt = "导入"
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { importMobileFile(url) }
    }

    func importMobileFile(_ url: URL) {
        var report: MobileImportReport?
        guard mutate({ report = try MobileHandoffImporter.importFile(url, into: store) }), let report else { return }
        importMessage = "手机包已读取，新增 \(report.inserted) 条，更新 \(report.updated) 条，重复 \(report.unchanged) 条，较旧 \(report.stale) 条。若记录含图号，使用前请核对当前版本的画面。"
    }

    @discardableResult
    func mutate(_ write: () throws -> Void) -> Bool {
        do {
            try write()
            workspace = try store.read()
            return true
        } catch {
            errorMessage = "私人记录操作未完成。\n" + String(describing: error)
            return false
        }
    }
}
