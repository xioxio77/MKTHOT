import AppKit
import MKTHOTCore
import SwiftUI

struct ReaderImagePane: View {
    @EnvironmentObject private var model: WorkbenchModel
    let researchCase: ResearchCase
    @ObservedObject var drafts: ReaderDrafts
    @Binding var zoomMode: ReaderZoomMode

    private var asset: String? {
        model.selectedAsset ?? researchCase.visualReferences.first?.asset
    }

    private var selectedReference: VisualReference? {
        researchCase.visualReferences.first { $0.asset == asset }
    }

    private var selectedReferenceIndex: Int? {
        researchCase.visualReferences.firstIndex { $0.asset == asset }
    }

    var body: some View {
        if researchCase.visualReferences.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "photo").font(.system(size: 26)).accessibilityHidden(true)
                Text("本案暂无原图").font(model.titleFont(18))
                Text("可以继续阅读正文和出处。").font(model.bodyFont(12))
            }
            .foregroundStyle(model.palette.muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(model.palette.canvas)
        } else {
            imageWorkbench
        }
    }

    private var hasLocalArtwork: Bool {
        asset.flatMap(model.imageURL) != nil
    }

    private var imageWorkbench: some View {
        VStack(spacing: 0) {
            ReaderImageToolbar(zoomMode: $zoomMode, hasArtwork: hasLocalArtwork)

            ReaderImageCanvas(
                imageURL: asset.flatMap(model.imageURL),
                zoomMode: zoomMode,
                markers: model.readerMarkers(in: researchCase, asset: asset),
                selectedMarkerID: model.focusedNoteID,
                onCanvasClick: addPin,
                onMarkerClick: focusNote
            )
            .background(Color.black.opacity(model.isDark ? 0.28 : 0.04))
            .overlay {
                if !hasLocalArtwork {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.text.image")
                                .foregroundStyle(model.palette.accent)
                            Text(selectedReferenceIndex.map { String(format: "图 %02d · LOCAL STUDY", $0 + 1) } ?? "LOCAL STUDY")
                                .font(model.monoFont(10))
                                .foregroundStyle(model.palette.accent)
                        }
                        if let ref = selectedReference {
                            Text(ref.label)
                                .font(model.titleFont(16))
                                .foregroundStyle(model.palette.ink)
                            if !ref.observation.isEmpty {
                                Text(ref.observation)
                                    .font(model.bodyFont(12))
                                    .foregroundStyle(model.palette.muted)
                                    .lineSpacing(4)
                            }
                            Text("目标本地文件名：materials/\(ref.asset)（公开仓库为版权合规未打包原图）")
                                .font(model.monoFont(10))
                                .foregroundStyle(model.palette.muted)
                                .textSelection(.enabled)
                            HStack(spacing: 8) {
                                let targetHref = !ref.sourcePageUrl.isEmpty ? ref.sourcePageUrl : ref.url
                                if let targetURL = URL(string: targetHref), ["http", "https"].contains(targetURL.scheme?.lowercased()) {
                                    Button {
                                        NSWorkspace.shared.open(targetURL)
                                    } label: {
                                        HStack(spacing: 5) {
                                            Text("打开原作出处")
                                            Image(systemName: "arrow.up.right")
                                        }
                                        .font(model.bodyFont(12).weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .foregroundStyle(.white)
                                        .background(model.palette.royal)
                                    }
                                    .buttonStyle(.plain)
                                }
                                Button {
                                    model.importLocalArtwork(for: ref)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "square.and.arrow.down")
                                        Text("导入本地原图…")
                                    }
                                    .font(model.bodyFont(12).weight(.medium))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .foregroundStyle(model.palette.ink)
                                    .overlay { Rectangle().stroke(model.palette.line, lineWidth: 1) }
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            Text("这张原图在本机不可用")
                                .font(model.bodyFont(12))
                                .foregroundStyle(model.palette.muted)
                        }
                    }
                    .padding(22)
                    .frame(maxWidth: 440, alignment: .leading)
                    .background(model.palette.surface)
                    .overlay { Rectangle().stroke(model.palette.line, lineWidth: 1) }
                    .padding(20)
                }
            }
            .accessibilityLabel("案例原图查看台")
            .accessibilityHint("滚轮或捏合缩放，拖拽平移，单击原图添加批注钉点")

            if let selectedReference, let selectedReferenceIndex {
                ReaderFigureCaption(reference: selectedReference, number: selectedReferenceIndex + 1)
            }

            ReaderThumbnailStrip(researchCase: researchCase)
        }
        .background(model.palette.surface)
        .onAppear(perform: chooseInitialAsset)
    }

    private func chooseInitialAsset() {
        if model.selectedAsset == nil, let first = researchCase.visualReferences.first?.asset {
            model.selectAsset(first)
        }
    }

    private func addPin(_ pin: Pin) {
        guard let asset else { return }
        let draft = drafts.createNote(caseID: researchCase.id, asset: asset, pin: pin,
                                      revision: try? researchCase.anchorRevision())
        model.focusedNoteID = draft.id
        model.readerTab = .notes
    }

    private func focusNote(_ noteID: String) {
        model.focusedNoteID = noteID
        model.readerTab = .notes
    }
}

private struct ReaderFigureCaption: View {
    @EnvironmentObject private var model: WorkbenchModel
    let reference: VisualReference
    let number: Int
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button(action: { expanded.toggle() }) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(String(format: "图 %02d", number))
                        .font(model.monoFont(9))
                        .foregroundStyle(model.palette.accent)
                    Text(reference.label)
                        .font(model.bodyFont(11))
                        .foregroundStyle(model.palette.ink)
                        .lineLimit(expanded ? nil : 1)
                    Spacer(minLength: 4)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9))
                        .foregroundStyle(model.palette.muted)
                }
            }
            .buttonStyle(.plain)
            if expanded, !reference.observation.isEmpty {
                Text(reference.observation)
                    .font(model.bodyFont(11))
                    .foregroundStyle(model.palette.muted)
                    .lineSpacing(3)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(model.palette.stamp)
        .overlay(alignment: .top) { Rectangle().fill(model.palette.line).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(model.palette.line).frame(height: 1) }
    }
}

private struct ReaderImageToolbar: View {
    @EnvironmentObject private var model: WorkbenchModel
    @Binding var zoomMode: ReaderZoomMode
    let hasArtwork: Bool

    var body: some View {
        HStack(spacing: 8) {
            Button("适合窗口") { zoomMode = .fit }
                .buttonStyle(ReaderToolbarButtonStyle(active: hasArtwork && zoomMode.basis == .fit, accent: model.palette.royal))
                .disabled(!hasArtwork)
            Button("100% 原像素") { zoomMode = .actualPixels }
                .buttonStyle(ReaderToolbarButtonStyle(active: hasArtwork && zoomMode.basis == .actualPixels, accent: model.palette.royal))
                .disabled(!hasArtwork)
            Spacer(minLength: 4)
            Button("暗室全屏", systemImage: "arrow.up.left.and.arrow.down.right") {
                model.inDarkroom = true
            }
            .labelStyle(.iconOnly)
            .help(hasArtwork ? "暗室全屏" : "导入本地原图后可开启暗室全屏")
            .buttonStyle(.plain)
            .disabled(!hasArtwork)
        }
        .font(model.monoFont(10))
        .foregroundStyle(model.palette.ink)
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(model.palette.surface)
        .overlay(alignment: .bottom) { Rectangle().fill(model.palette.line).frame(height: 1) }
    }
}

struct ReaderToolbarButtonStyle: ButtonStyle {
    let active: Bool
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .foregroundStyle(active ? Color.white : .primary)
            .background(active ? accent : Color.clear)
            .overlay { Rectangle().stroke(active ? accent : Color.secondary.opacity(0.35), lineWidth: 1) }
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

private struct ReaderThumbnailStrip: View {
    @EnvironmentObject private var model: WorkbenchModel
    let researchCase: ResearchCase

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(researchCase.visualReferences.enumerated()), id: \.element.asset) { offset, reference in
                    Button {
                        model.selectAsset(reference.asset)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            ReaderThumbnail(url: model.imageURL(asset: reference.asset))
                            Text(String(format: "%02d", offset + 1))
                                .font(model.monoFont(9))
                        }
                        .padding(5)
                        .frame(width: 82)
                        .background(model.selectedAsset == reference.asset ? model.palette.stamp : model.palette.surface)
                        .overlay {
                            Rectangle().stroke(
                                model.selectedAsset == reference.asset ? model.palette.accent : model.palette.line,
                                lineWidth: 1
                            )
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("第 \(offset + 1) 张图，\(reference.label)")
                }
            }
            .padding(10)
        }
        .scrollIndicators(.hidden)
        .frame(height: 104)
        .background(model.palette.canvas)
        .overlay(alignment: .top) { Rectangle().fill(model.palette.line).frame(height: 1) }
    }
}

private struct ReaderThumbnail: View {
    let url: URL?

    var body: some View {
        LocalArtwork(url: url, maxPixelSize: 192) {
            Image(systemName: "photo")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: 58)
        .accessibilityHidden(true)
    }
}

struct ReaderDarkroom: View {
    @EnvironmentObject private var model: WorkbenchModel
    let researchCase: ResearchCase
    @ObservedObject var drafts: ReaderDrafts
    @State private var zoomMode: ReaderZoomMode = .fit
    private let palette = PaperPalette(dark: true)

    private var asset: String? { model.selectedAsset ?? researchCase.visualReferences.first?.asset }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(asset ?? researchCase.title)
                    .font(model.monoFont(10))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
                Spacer()
                Button("适合窗口") { zoomMode = .fit }.buttonStyle(.plain)
                Button("100% 原像素") { zoomMode = .actualPixels }.buttonStyle(.plain)
                Button("退出暗室", systemImage: "xmark", action: { model.inDarkroom = false })
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 48)
            .background(palette.surface)

            ReaderImageCanvas(
                imageURL: asset.flatMap(model.imageURL),
                zoomMode: zoomMode,
                markers: model.readerMarkers(in: researchCase, asset: asset),
                selectedMarkerID: model.focusedNoteID,
                onCanvasClick: addPin,
                onMarkerClick: focusNote
            )
            .background(palette.canvas)
        }
        .background(palette.canvas)
    }

    private func addPin(_ pin: Pin) {
        guard let asset else { return }
        let draft = drafts.createNote(caseID: researchCase.id, asset: asset, pin: pin,
                                      revision: try? researchCase.anchorRevision())
        model.focusedNoteID = draft.id
        model.inDarkroom = false
        model.readerTab = .notes
    }

    private func focusNote(_ id: String) {
        model.focusedNoteID = id
        model.inDarkroom = false
        model.readerTab = .notes
    }
}

extension WorkbenchModel {
    func readerMarkers(in item: ResearchCase, asset: String?) -> [ReaderPinMarker] {
        guard let asset, let revision = try? item.anchorRevision() else { return [] }
        let saved = workspace.figureNotes.filter {
            $0.caseId == item.id && $0.caseRevision == revision && $0.asset == asset
        }
        let savedIDs = Set(saved.map(\.id))
        let drafts = readerDrafts.notes(caseID: item.id, asset: asset, revision: revision)
            .filter { !savedIDs.contains($0.id) }
        let pins = saved.map { ($0.id, $0.pin, $0.withdrawn) } + drafts.map { ($0.id, $0.pin, $0.withdrawn) }
        return pins.enumerated().compactMap { index, entry in
            guard let pin = entry.1, !entry.2 else { return nil }
            return ReaderPinMarker(id: entry.0, pin: pin, number: index + 1)
        }
    }
}
