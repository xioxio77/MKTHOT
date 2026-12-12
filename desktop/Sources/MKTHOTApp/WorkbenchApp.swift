import AppKit
import SwiftUI

private final class AppActivationDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main
struct WorkbenchApp: App {
    @NSApplicationDelegateAdaptor(AppActivationDelegate.self) private var activationDelegate
    @StateObject private var model = WorkbenchModel(autoLoad: false)

    var body: some Scene {
        Window("MKTHOT 学习工作站", id: "workbench") {
            WorkbenchWindow().environmentObject(model)
                .task { await model.loadCatalogAfterLaunch() }
        }
        .defaultSize(width: 1220, height: 800)
        .windowResizability(.automatic)
        .commands {
            CommandGroup(after: .textEditing) {
                Button("全局搜索") { model.showSearch = true }.keyboardShortcut("f").disabled(!model.catalogReady)
            }
            CommandMenu("工作台") {
                Group {
                    ForEach(Station.allCases, id: \.self) { station in
                        Button(station.rawValue) { model.navigate(station) }
                            .keyboardShortcut(station.shortcut, modifiers: .command)
                    }
                    Divider()
                    Button("重新读取案例主库") { model.reloadCatalog() }.keyboardShortcut("r")
                    Divider()
                    Button("放大字号") { model.typeStep = min(4, model.typeStep + 1) }.keyboardShortcut("+")
                    Button("放大字号（等号键）") { model.typeStep = min(4, model.typeStep + 1) }.keyboardShortcut("=")
                    Button("缩小字号") { model.typeStep = max(-2, model.typeStep - 1) }.keyboardShortcut("-")
                    Button("还原字号") { model.typeStep = 0 }.keyboardShortcut("0")
                    Divider()
                    Button(model.isDark ? "切到暖纸" : "切到暗室") { model.isDark.toggle() }
                    Divider()
                    Button("历史 Agent 讨论…") { model.showAgentHistory = true }
                    Button("Obsidian 沉淀候选…") { model.showCandidateLibrary = true }
                    Divider()
                    Button("迁移旧版工作站数据…") { model.migrateLegacyData() }
                    Button("导出工作区备份…") { model.exportFullBackup() }
                    Button("预览并恢复备份…") { model.restoreFullBackup() }
                }.disabled(!model.catalogReady)
            }
        }
    }
}

struct WorkbenchWindow: View {
    @EnvironmentObject private var model: WorkbenchModel
    var rememberWindow = true

    var body: some View {
        VStack(spacing: 0) {
            if !model.inDarkroom {
                topBar.disabled(!model.catalogReady)
                Rectangle().fill(model.palette.black).frame(height: 1)
            }
            if let issue = model.loadError {
                VStack(alignment: .leading, spacing: 14) {
                    Text("工作台暂未打开").font(model.titleFont(28))
                    Text(issue).font(model.bodyFont()).textSelection(.enabled)
                    HStack(spacing: 10) {
                        Button("重新读取") { Task { await model.loadCatalogAfterLaunch() } }
                        Button("选择 MKTHOT 仓库目录…") { model.chooseRepositoryDirectory() }
                    }
                }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if !model.catalogReady {
                ProgressView("正在读取案例与私人记录…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                switch model.station {
                case .desk: DeskView()
                case .reader: ReaderView()
                case .topics: TopicsView()
                }
            }
        }
        .frame(minWidth: 640, maxWidth: .infinity, minHeight: 520, maxHeight: .infinity)
        .background(PaperGrid(palette: model.palette))
        .foregroundStyle(model.palette.ink)
        .font(model.bodyFont())
        .tint(model.palette.accent)
        .environment(\.artworkGeneration, model.artworkGeneration)
        .preferredColorScheme(model.isDark ? .dark : .light)
        .background { if rememberWindow { WindowMemory() } }
        .sheet(isPresented: $model.showSearch) { SearchPanel() }
        .sheet(isPresented: $model.showCandidateLibrary) { CandidateLibraryView() }
        .sheet(isPresented: $model.showAgentHistory) { AgentResultsReviewView(scope: nil) }
        .sheet(item: $model.transferReport) { report in WorkspaceTransferReportView(report: report) }
        .sheet(item: $model.detachedIdea) { idea in
            VStack(alignment: .leading, spacing: 16) {
                Text(idea.title).font(model.titleFont(24))
                ScrollView { Text(idea.bodyMarkdown).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                Button("关闭") { model.detachedIdea = nil }.keyboardShortcut(.cancelAction)
            }.padding(24).frame(width: 460, height: 340).background(model.palette.canvas)
        }
        .alert("工作台", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("知道了") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !model.inDarkroom, let message = model.importMessage {
                HStack {
                    Text(message).font(model.bodyFont(12)).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("关闭") { model.importMessage = nil }.buttonStyle(.plain)
                }.padding(8).background(model.palette.stamp)
            }
        }
    }

    private var topBar: some View {
        GeometryReader { proxy in
            let expanded = proxy.size.width >= 760
            bar(expanded: expanded)
                .padding(.horizontal, expanded ? 20 : 10)
                .frame(maxHeight: .infinity)
        }
        .frame(height: 50)
        .foregroundStyle(.white)
        .background(model.palette.royal)
    }

    private func bar(expanded: Bool) -> some View {
        HStack(spacing: expanded ? 16 : 8) {
            Button { model.navigate(.desk) } label: {
                HStack(alignment: .center, spacing: 3) {
                    Text("MKT")
                    Text("✦").font(.system(size: expanded ? 16 : 12))
                    Text("HOT")
                }
                .font(.system(size: expanded ? 30 : 23, weight: .heavy, design: .serif).italic())
                .tracking(-1.3)
            }
            .accessibilityLabel("MKTHOT 策展桌面")
            Rectangle().fill(.white.opacity(0.55)).frame(width: 1, height: 24)
            HStack(spacing: expanded ? 6 : 2) {
                ForEach(Station.allCases, id: \.self) { section in
                    let selected = section == model.station
                    Button { model.navigate(section) } label: {
                        Text(section.rawValue)
                            .font(model.bodyFont(expanded ? 13 : 12).weight(.semibold))
                            .fixedSize()
                            .padding(.horizontal, expanded ? 10 : 6).padding(.vertical, 5)
                            .foregroundStyle(selected ? model.palette.royal : Color.white)
                            .background(selected ? Color.white : .clear)
                            .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Spacer(minLength: 4)
            Button { model.showSearch = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                    if expanded {
                        Text("搜索").font(model.bodyFont(12))
                        Text("⌘F").font(model.monoFont(10))
                    }
                }
                .padding(5)
                .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.55)).frame(height: 1) }
            }.help("全局搜索（⌘F）").accessibilityLabel("全局搜索")
            Menu {
                Button("放大字号（⌘+）") { model.typeStep = min(4, model.typeStep + 1) }
                Button("缩小字号（⌘−）") { model.typeStep = max(-2, model.typeStep - 1) }
                Button("还原字号（⌘0）") { model.typeStep = 0 }
            } label: {
                HStack(spacing: 3) {
                    Text("字号").font(model.bodyFont(12))
                    Image(systemName: "chevron.down").imageScale(.small)
                }
                .foregroundStyle(.white)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).tint(.white)
            .fixedSize().accessibilityLabel("调节字号")
            Button { model.isDark.toggle() } label: {
                HStack(spacing: 5) {
                    Image(systemName: model.isDark ? "sun.max" : "moon")
                    if expanded { Text(model.isDark ? "暖纸" : "暗室").font(model.bodyFont(12)) }
                }.padding(5)
            }.accessibilityLabel(model.isDark ? "切到暖纸" : "切到暗室")
        }
        .buttonStyle(.plain).lineLimit(1)
    }
}

/// Register only the primary window. Darkroom and file panels must not replace its saved frame.
private struct WindowMemory: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window.frameAutosaveName != "MKTHOT-v2-main" else { return }
            window.minSize = NSSize(width: 640, height: 560)
            let name = NSWindow.FrameAutosaveName("MKTHOT-v2-main")
            _ = window.setFrameUsingName(name)
            window.setFrameAutosaveName(name)
        }
    }
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
