import AppKit
import MKTHOTCore
import SwiftUI

struct ReaderView: View {
    @EnvironmentObject private var model: WorkbenchModel
    @State private var zoomMode: ReaderZoomMode = .fit
    @State private var readerEnteredFullScreen = false

    var body: some View {
        if let researchCase = model.selectedCase {
            ZStack {
                GeometryReader { proxy in
                    if researchCase.visualReferences.isEmpty {
                        VStack(spacing: 0) {
                            HStack(spacing: 8) {
                                Image(systemName: "text.page")
                                Text("本案暂未收录原图")
                            }
                            .font(model.bodyFont(11))
                            .foregroundStyle(model.palette.muted)
                            .padding(.horizontal, 14)
                            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                            .background(model.palette.stamp.opacity(0.45))
                            .overlay(alignment: .bottom) { Divider() }
                            .accessibilityIdentifier("reader-no-artwork-notice")
                            ReaderInspector(researchCase: researchCase, expandsArticle: true)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    } else {
                        HStack(spacing: 0) {
                            ReaderImagePane(
                                researchCase: researchCase,
                                drafts: model.readerDrafts,
                                zoomMode: $zoomMode
                            )
                            .frame(width: proxy.size.width * 0.48)
                            Divider().overlay(model.palette.line)
                            ReaderInspector(researchCase: researchCase)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
                if model.inDarkroom && !researchCase.visualReferences.isEmpty {
                    ReaderDarkroom(researchCase: researchCase, drafts: model.readerDrafts)
                        .environmentObject(model)
                }
            }
            .background(model.palette.canvas)
            .onChange(of: model.inDarkroom) { active in
                guard let window = NSApp.keyWindow else { return }
                if active, !window.styleMask.contains(.fullScreen) {
                    readerEnteredFullScreen = true
                    window.toggleFullScreen(nil)
                } else if !active, readerEnteredFullScreen, window.styleMask.contains(.fullScreen) {
                    readerEnteredFullScreen = false
                    window.toggleFullScreen(nil)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in
                if model.inDarkroom { model.inDarkroom = false }
                readerEnteredFullScreen = false
            }
            .onDisappear(perform: leaveDarkroom)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "rectangle.stack").font(.system(size: 28))
                Text("选择一个案例").font(model.titleFont(20))
                Text("从桌面展墙进入案例，开始看图和记录。")
                    .font(model.bodyFont(12))
                    .foregroundStyle(model.palette.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(model.palette.canvas)
        }
    }

    private func leaveDarkroom() {
        model.inDarkroom = false
        if readerEnteredFullScreen, let window = NSApp.keyWindow,
            window.styleMask.contains(.fullScreen)
        {
            readerEnteredFullScreen = false
            window.toggleFullScreen(nil)
        }
    }
}

private struct ReaderInspector: View {
    @EnvironmentObject private var model: WorkbenchModel
    let researchCase: ResearchCase
    var expandsArticle = false

    var body: some View {
        VStack(spacing: 0) {
            ReaderTabBar()
            ReaderCaseActions(caseID: researchCase.id)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            Divider()
            Group {
                switch model.readerTab {
                case .article:
                    ResearchArticleView(
                        researchCase: researchCase,
                        expandsToAvailableWidth: expandsArticle
                    )
                case .notes:
                    ReaderNotesTab(researchCase: researchCase, drafts: model.readerDrafts)
                case .brainstorm:
                    ReaderBrainstormTab(researchCase: researchCase, drafts: model.readerDrafts)
                case .sources:
                    ReaderSourcesTab(researchCase: researchCase)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(model.palette.surface)
    }
}

private struct ReaderTabBar: View {
    @EnvironmentObject private var model: WorkbenchModel

    private let tabs: [(ReaderTab, String)] = [
        (.article, "深研正文"), (.notes, "批注"), (.brainstorm, "脑暴随想"), (.sources, "出处"),
    ]

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(tabs, id: \.0) { tab, title in
                    Button(title) { model.readerTab = tab }
                        .buttonStyle(.plain)
                        .font(model.bodyFont(12))
                        .foregroundStyle(model.readerTab == tab ? model.palette.accent : model.palette.muted)
                        .padding(.horizontal, 13)
                        .frame(height: 44)
                        .overlay(alignment: .bottom) {
                            Rectangle()
                                .fill(model.readerTab == tab ? model.palette.accent : Color.clear)
                                .frame(height: 2)
                        }
                }
            }
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) { Rectangle().fill(model.palette.line).frame(height: 1) }
    }
}

private struct ReaderSourcesTab: View {
    @EnvironmentObject private var model: WorkbenchModel
    let researchCase: ResearchCase

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(researchCase.sources, id: \.id) { source in
                        VStack(alignment: .leading, spacing: 5) {
                            Text("[\(source.id)]").font(model.monoFont(9)).foregroundStyle(model.palette.accent)
                            if let url = validWebURL(source.url) {
                                Link(destination: url) {
                                    Text(source.title).font(model.bodyFont(13)).foregroundStyle(model.palette.accent)
                                }
                            } else {
                                Text(source.title).font(model.bodyFont(13)).foregroundStyle(model.palette.ink)
                            }
                            Text(source.publisher).font(model.monoFont(9)).foregroundStyle(model.palette.muted)
                            if !source.note.isEmpty {
                                Text(source.note).font(model.bodyFont(12)).foregroundStyle(model.palette.ink)
                            }
                        }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(model.focusedSourceID == source.id ? model.palette.stamp : model.palette.canvas)
                        .overlay { Rectangle().stroke(model.focusedSourceID == source.id ? model.palette.accent : model.palette.line,
                            lineWidth: model.focusedSourceID == source.id ? 2 : 1) }
                        .id(source.id)
                    }
                }
                .padding(18)
            }
            .task(id: model.focusedSourceID) {
                guard let id = model.focusedSourceID,
                      researchCase.sources.contains(where: { $0.id == id }) else { return }
                await Task.yield()
                withAnimation { scroll.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func validWebURL(_ value: String) -> URL? {
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(),
            scheme == "https" || scheme == "http", url.host != nil
        else { return nil }
        return url
    }
}

struct ReaderPrimaryButtonStyle: ButtonStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 32)
            .background(color.opacity(configuration.isPressed ? 0.72 : 1))
    }
}
