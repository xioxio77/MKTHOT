import AppKit
import SwiftUI
import MKTHOTCore

struct DeskView: View {
    @EnvironmentObject private var model: WorkbenchModel
    @State private var displayMode: DisplayMode = .wall
    @State private var readingFilter: ReadingFilter = .all
    @State private var theme = "全部主题"
    @State private var showingOriginals = false

    private enum DisplayMode: String, CaseIterable {
        case wall = "展墙"
        case table = "目录表"
    }

    private enum ReadingFilter: String, CaseIterable {
        case all = "全部"
        case unread = "未读"
        case read = "已读"
    }

    private var palette: PaperPalette { model.palette }

    private var themes: [String] {
        ["全部主题"] + Set(model.cases.flatMap { $0.themes ?? [] }).sorted()
    }

    private var visibleCases: [ResearchCase] {
        model.cases.filter { item in
            let readingMatches = switch readingFilter {
            case .all: true
            case .unread: !model.workspace.readIds.contains(item.id)
            case .read: model.workspace.readIds.contains(item.id)
            }
            let themeMatches = theme == "全部主题" || (item.themes ?? []).contains(theme)
            return readingMatches && themeMatches
        }
    }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                caseLibrary.frame(width: min(proxy.size.width - 238, proxy.size.width * 0.65))
                Rectangle().fill(palette.line).frame(width: 1)
                deskSidebar.frame(maxWidth: .infinity)
            }
            .background { PaperGrid(palette: palette) }
        }
        .sheet(isPresented: $showingOriginals) { PersonalOriginalsView() }
    }

    private var caseLibrary: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("原作展墙")
                        .font(model.titleFont(23).weight(.semibold))
                    Spacer()
                    Text("\(visibleCases.count) 案")
                        .font(model.monoFont(11))
                        .foregroundStyle(palette.muted)
                }
                HStack(spacing: 8) {
                    deskMenu(readingFilter.rawValue, values: ReadingFilter.allCases.map(\.rawValue)) {
                        readingFilter = ReadingFilter(rawValue: $0) ?? .all
                    }
                    deskMenu(theme, values: themes) { theme = $0 }
                    Spacer(minLength: 4)
                    displaySwitch
                }
            }
            .padding(18)
            .background(palette.surface)
            .overlay(alignment: .bottom) { Divider().foregroundStyle(palette.line) }

            ScrollView {
                if visibleCases.isEmpty {
                    emptyCases
                } else if displayMode == .wall {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(minimum: 140), spacing: 12),
                            GridItem(.flexible(minimum: 140), spacing: 12),
                        ],
                        alignment: .leading,
                        spacing: 12
                    ) {
                        ForEach(visibleCases, id: \.id) { item in
                            CasePoster(item: item, palette: palette) {
                                model.selectCase(item.id)
                            }
                        }
                    }
                    .padding(18)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(visibleCases.enumerated()), id: \.element.id) { index, item in
                            CaseRow(index: index + 1, item: item, palette: palette) {
                                model.selectCase(item.id)
                            }
                        }
                    }
                    .padding(18)
                }
            }
            .scrollIndicators(.visible)
        }
    }

    private var deskSidebar: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ResumeStamp(palette: palette)
                    let originals = model.workspace.originals
                    DeskSection(title: "个人原件", count: originals.articles.count + originals.captures.count + originals.videos.count, palette: palette) {
                        Button { showingOriginals = true } label: {
                            Label("浏览个人原件", systemImage: "doc.on.doc")
                                .font(model.bodyFont(13).weight(.medium))
                                .foregroundStyle(palette.accent)
                                .padding(.vertical, 5)
                        }
                        .buttonStyle(.plain)
                        Text("文章 \(originals.articles.count) · 截图与照片 \(originals.captures.count) · 视频 \(originals.videos.count)")
                            .font(model.monoFont(10)).foregroundStyle(palette.muted)
                    }
                    TopicSummary(palette: palette)
                    BrainstormSummary(palette: palette)
                    MobileInbox(palette: palette)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollIndicators(.visible)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button("导入手机包") { model.importMobilePackage() }
                        .buttonStyle(DeskBorderButton(palette: palette))
                    Menu("备份与恢复") {
                        Button("导出工作区备份…") { model.exportFullBackup() }
                        Button("预览并恢复备份…") { model.restoreFullBackup() }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                Text("数据存储：本地 JSON（0600）")
                    .font(model.monoFont(9))
                    .foregroundStyle(palette.muted)
            }
            .font(model.bodyFont(12))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(palette.surface)
            .overlay(alignment: .top) { Divider().foregroundStyle(palette.line) }
        }
    }

    private func deskMenu(_ title: String, values: [String], action: @escaping (String) -> Void) -> some View {
        Menu {
            ForEach(values, id: \.self) { value in
                Button(value) { action(value) }
            }
        } label: {
            Text(title).font(model.bodyFont(12)).lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private var displaySwitch: some View {
        HStack(spacing: 0) {
            ForEach(DisplayMode.allCases, id: \.self) { mode in
                Button("[ \(mode.rawValue) ]") { displayMode = mode }
                    .buttonStyle(.plain)
                    .font(model.monoFont(11))
                    .foregroundStyle(displayMode == mode ? palette.accent : palette.muted)
                    .padding(.horizontal, 3)
            }
        }
    }

    private var emptyCases: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("没有匹配的案例")
                .font(model.titleFont(19).weight(.semibold))
            Text("可以调整阅读状态、主题或搜索词。")
                .font(model.bodyFont(13))
                .foregroundStyle(palette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
    }
}

private struct CasePoster: View {
    @EnvironmentObject private var model: WorkbenchModel
    let item: ResearchCase
    let palette: PaperPalette
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                CaseArtwork(item: item, palette: palette)
                    .frame(height: 174)
                    .clipped()
                VStack(alignment: .leading, spacing: 7) {
                    Text(item.title)
                        .font(model.titleFont(17).weight(.semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(2)
                    Text(item.question)
                        .font(model.bodyFont(11))
                        .foregroundStyle(palette.muted)
                        .lineLimit(2)
                    HStack {
                        Text(item.themes?.first ?? "未分类")
                        Spacer()
                        Text("\(item.visualReferences.count) 图")
                    }
                    .font(model.monoFont(9))
                    .foregroundStyle(palette.muted)
                }
                .padding(11)
            }
            .background(palette.surface)
            .overlay { Rectangle().stroke(palette.line, lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("打开案例：\(item.title)")
    }
}

private struct CaseArtwork: View {
    @EnvironmentObject private var model: WorkbenchModel
    let item: ResearchCase
    let palette: PaperPalette

    private var preferredAsset: String? {
        if let representative = item.webEdition?.representativeAsset, !representative.isEmpty {
            return representative
        }
        return item.visualReferences.first?.asset
    }

    var body: some View {
        LocalArtwork(
            url: preferredAsset.flatMap(model.imageURL(asset:)),
            maxPixelSize: 720
        ) {
            ZStack(alignment: .topLeading) {
                palette.stamp
                if item.visualReferences.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "photo")
                        Text("暂无原图")
                            .font(model.monoFont(10).weight(.semibold))
                        Text(item.title.prefix(12))
                            .font(model.titleFont(16).weight(.semibold))
                    }
                    .foregroundStyle(palette.royal)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text((item.valueType ?? "case").uppercased())
                                .font(model.monoFont(9).weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .foregroundStyle(.white)
                                .background(palette.royal)
                            Spacer()
                            Text("\(item.visualReferences.count) FIGS · PROVENANCE")
                                .font(model.monoFont(9))
                                .foregroundStyle(palette.accent)
                        }
                        Spacer(minLength: 4)
                        Text(item.dek)
                            .font(model.titleFont(14).weight(.semibold))
                            .foregroundStyle(palette.ink)
                            .lineLimit(3)
                            .lineSpacing(3)
                        Text("公开仓未打包版权原图 · 点击进入读全文与出处")
                            .font(model.monoFont(9))
                            .foregroundStyle(palette.muted)
                            .lineLimit(1)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.canvas)
    }
}

private struct CaseRow: View {
    @EnvironmentObject private var model: WorkbenchModel
    let index: Int
    let item: ResearchCase
    let palette: PaperPalette
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(String(format: "%02d", index))
                    .font(model.monoFont(10))
                    .foregroundStyle(palette.accent)
                    .frame(width: 24, alignment: .leading)
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title)
                        .font(model.titleFont(16).weight(.semibold))
                        .foregroundStyle(palette.ink)
                    Text(item.dek)
                        .font(model.bodyFont(11))
                        .foregroundStyle(palette.muted)
                        .lineLimit(2)
                }
                Spacer()
                Text("\(item.visualReferences.count)")
                    .font(model.monoFont(10))
                    .foregroundStyle(palette.muted)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Divider().foregroundStyle(palette.line) }
        }
        .buttonStyle(.plain)
    }
}

private struct ResumeStamp: View {
    @EnvironmentObject private var model: WorkbenchModel
    let palette: PaperPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("上次停下").font(model.bodyFont(12).weight(.semibold))
                Spacer()
                Image(systemName: "bookmark").font(.system(size: 15)).accessibilityHidden(true)
            }.foregroundStyle(model.isDark ? palette.accent : palette.royal)
            if let session = model.workspace.lastSession,
               let item = model.cases.first(where: { $0.id == session.caseId }) {
                Text(item.title)
                    .font(model.titleFont(20).weight(.semibold))
                    .foregroundStyle(palette.ink)
                HStack {
                    Text(session.asset.flatMap { asset in
                        item.visualReferences.firstIndex(where: { $0.asset == asset }).map { String(format: "图 %02d", $0 + 1) }
                    } ?? "正文")
                    if let index = session.sectionIndex, item.sections.indices.contains(index) {
                        Text("第 \(index + 1) 节").foregroundStyle(palette.muted)
                    }
                    Spacer()
                    Button("继续") { model.resume() }
                        .buttonStyle(.plain)
                        .foregroundStyle(palette.accent)
                }
                .font(model.monoFont(11))
            } else {
                Text("打开一个案例后，这里会记住上次阅读位置。")
                    .font(model.bodyFont(12))
                    .foregroundStyle(palette.muted)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.stamp)
        .overlay { Rectangle().strokeBorder(palette.royal.opacity(0.38), style: StrokeStyle(lineWidth: 1, dash: [2, 3])) }
    }
}

private struct TopicSummary: View {
    @EnvironmentObject private var model: WorkbenchModel
    let palette: PaperPalette

    var body: some View {
        DeskSection(title: "专题", count: model.workspace.topics.count, palette: palette) {
            if model.workspace.topics.isEmpty {
                DeskEmptyLine(text: "尚未建立专题。", palette: palette)
            } else {
                ForEach(model.workspace.topics.prefix(4)) { topic in
                    Button { model.openTopic(topic.id) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(topic.title).font(model.titleFont(15).weight(.semibold))
                            Text(topic.question).font(model.bodyFont(11)).foregroundStyle(palette.muted).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct BrainstormSummary: View {
    @EnvironmentObject private var model: WorkbenchModel
    let palette: PaperPalette

    var body: some View {
        DeskSection(title: "脑暴", count: model.workspace.brainstorms.count, palette: palette) {
            if model.workspace.brainstorms.allSatisfy(\.withdrawn) {
                DeskEmptyLine(text: "脑暴随想会按最近编辑出现在这里。", palette: palette)
            } else {
                ForEach(model.workspace.brainstorms.filter { !$0.withdrawn }.sorted { $0.updatedAt > $1.updatedAt }.prefix(4)) { note in
                    Button { model.openBrainstorm(note) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(note.title).font(model.titleFont(15).weight(.semibold))
                            Text(note.bodyMarkdown).font(model.bodyFont(11)).foregroundStyle(palette.muted).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct MobileInbox: View {
    @EnvironmentObject private var model: WorkbenchModel
    let palette: PaperPalette

    @State private var showsDigested = false

    private var activeItems: [CollectedItem] {
        showsDigested ? model.digestedItems : model.pendingItems
    }

    var body: some View {
        if !model.pendingItems.isEmpty || !model.digestedItems.isEmpty {
            DeskSection(title: "手机收件箱", count: activeItems.count, palette: palette) {
                Picker("收件状态", selection: $showsDigested) {
                    Text("待处理 \(model.pendingItems.count)").tag(false)
                    Text("已消化 \(model.digestedItems.count)").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.vertical, 5)
                if activeItems.isEmpty {
                    DeskEmptyLine(
                        text: showsDigested ? "还没有已消化的手机收件。" : "手机收件已经全部消化。",
                        palette: palette)
                }
                ForEach(activeItems, id: \.itemId) { item in
                    VStack(alignment: .leading, spacing: 5) {
                        Button { model.showCollectedItem(item) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(displayNote(for: item))
                                    .font(model.bodyFont(12))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                                HStack(spacing: 7) {
                                    Text(item.kind.inboxLabel)
                                        .foregroundStyle(palette.accent)
                                        .fixedSize()
                                    Text(caseTitle(for: item))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    if let figureNumber = item.figureNumber {
                                        Text(figureLabel(figureNumber))
                                            .foregroundStyle(palette.accent)
                                            .fixedSize()
                                    }
                                }
                                .font(model.monoFont(9))
                                .foregroundStyle(palette.muted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("打开手机收件：\(displayNote(for: item))")
                        .accessibilityHint(item.figureNumber.map { "打开对应案例的图 \($0)" } ?? "打开对应案例")
                        Button {
                            if showsDigested { model.restoreCollectedItem(item) }
                            else { model.digest(itemID: item.itemId) }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: showsDigested ? "arrow.uturn.backward" : "square")
                                Text(showsDigested ? "恢复到待处理" : "标记已消化")
                            }
                            .font(model.bodyFont(11))
                            .foregroundStyle(palette.accent)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(showsDigested ? "从已消化记录恢复到待处理" : "从待处理收件箱收起")
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    private func displayNote(for item: CollectedItem) -> String {
        guard let note = item.note, !note.isEmpty else { return "待深入线索" }
        return note
    }

    private func caseTitle(for item: CollectedItem) -> String {
        model.cases.first(where: { $0.id == item.caseId })?.title ?? item.caseId
    }

    private func figureLabel(_ number: Int) -> String {
        let digits = String(number)
        return "图 " + String(repeating: "0", count: max(0, 2 - digits.count)) + digits
    }
}

private struct DeskSection<Content: View>: View {
    @EnvironmentObject private var model: WorkbenchModel
    let title: String
    let count: Int
    let palette: PaperPalette
    @ViewBuilder let content: Content

    init(title: String, count: Int, palette: PaperPalette, @ViewBuilder content: () -> Content) {
        self.title = title
        self.count = count
        self.palette = palette
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(model.titleFont(18).weight(.semibold))
                Spacer()
                Text("\(count)").font(model.monoFont(10)).foregroundStyle(palette.muted)
            }
            Divider().foregroundStyle(palette.line)
            content
        }
    }
}

private struct DeskEmptyLine: View {
    @EnvironmentObject private var model: WorkbenchModel
    let text: String
    let palette: PaperPalette
    var body: some View {
        Text(text)
            .font(model.bodyFont(12))
            .foregroundStyle(palette.muted)
            .padding(.vertical, 8)
    }
}

private struct DeskBorderButton: ButtonStyle {
    @EnvironmentObject private var model: WorkbenchModel
    let palette: PaperPalette
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(model.bodyFont(12).weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(palette.ink)
            .background(configuration.isPressed ? palette.stamp : palette.surface)
            .overlay { Rectangle().stroke(palette.line, lineWidth: 1) }
    }
}
