import AppKit
import MKTHOTCore
import SwiftUI
import UniformTypeIdentifiers

struct PersonalOriginalsView: View {
    @EnvironmentObject private var model: WorkbenchModel
    @Environment(\.dismiss) private var dismiss
    @State private var selection: OriginalSelection?
    @State private var captureDraft: OriginalCapture?
    @State private var videoDraft: ExternalVideoReference?
    @State private var pendingDeletion: OriginalSelection?
    @State private var removalError: String?

    init(initialSelection: OriginalSelection? = nil) {
        _selection = State(initialValue: initialSelection)
    }

    private var originals: OriginalIndex { model.workspace.originals }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("个人原件").font(model.titleFont(18).weight(.semibold))
                Spacer()
                Menu("新增", systemImage: "plus") {
                    Button("本机照片…") { chooseCapture(kind: .photo) }
                    Button("本机截图…") { chooseCapture(kind: .screenshot) }
                    Button("外链视频…", action: createVideo)
                }
                editControls
                Button("完成", action: dismiss.callAsFunction)
                    .accessibilityIdentifier("personal-originals-close")
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(model.palette.surface)
            .overlay(alignment: .bottom) { Divider() }

            NavigationSplitView {
                List(selection: $selection) {
                    Section("文章") {
                        ForEach(originals.articles) { article in
                            Label(article.title, systemImage: "doc.richtext")
                                .tag(OriginalSelection.article(article.id))
                        }
                    }
                    Section("截图与照片") {
                        ForEach(originals.captures) { capture in
                            Label(capture.title ?? URL(fileURLWithPath: capture.path).lastPathComponent,
                                  systemImage: capture.kind == .photo ? "photo" : "rectangle.inset.filled")
                                .tag(OriginalSelection.capture(capture.id))
                        }
                    }
                    Section("外部视频") {
                        ForEach(originals.videos) { video in
                            Label(video.title, systemImage: "play.rectangle")
                                .tag(OriginalSelection.video(video.id))
                        }
                    }
                }.frame(minWidth: 180)
            } detail: {
                OriginalDetailView(originals: originals, selection: selection).id(selection)
            }
            .navigationSplitViewStyle(.balanced)
        }
        .frame(minWidth: 560, minHeight: 460)
        .background { PaperGrid(palette: model.palette) }
        .safeAreaInset(edge: .top, spacing: 0) { InlineErrorBanner(message: $removalError) }
        .onAppear(perform: selectFirstItemIfNeeded)
        .onExitCommand(perform: dismiss.callAsFunction)
        .sheet(item: $captureDraft) { capture in
            OriginalCaptureEditor(capture: capture) { saved in
                guard model.saveOriginalCapture(saved) else {
                    let message = model.errorMessage
                    model.errorMessage = nil
                    return message
                }
                model.errorMessage = nil
                selection = .capture(saved.id)
                captureDraft = nil
                return nil
            }.environmentObject(model)
        }
        .sheet(item: $videoDraft) { video in
            OriginalVideoEditor(video: video) { saved in
                guard model.saveOriginalVideo(saved) else {
                    let message = model.errorMessage
                    model.errorMessage = nil
                    return message
                }
                model.errorMessage = nil
                selection = .video(saved.id)
                videoDraft = nil
                return nil
            }.environmentObject(model)
        }
        .confirmationDialog("移除这份个人原件？", isPresented: deletionPresented,
                            titleVisibility: .visible, presenting: pendingDeletion) { item in
            Button("移除索引", role: .destructive) { remove(item) }
            Button("取消", role: .cancel) { pendingDeletion = nil }
        } message: { item in
            Text(deletionMessage(item))
        }
    }

    @ViewBuilder private var editControls: some View {
        switch selection {
        case .some(.capture(let id)):
            Button("编辑") { captureDraft = originals.captures.first { $0.id == id } }
            Button("移除", role: .destructive) { pendingDeletion = selection }
        case .some(.video(let id)):
            Button("编辑") { videoDraft = originals.videos.first { $0.id == id } }
            Button("移除", role: .destructive) { pendingDeletion = selection }
        case .some(.article), .none:
            EmptyView()
        }
    }

    private var deletionPresented: Binding<Bool> {
        Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } })
    }

    private func selectFirstItemIfNeeded() {
        guard selection == nil else { return }
        if let article = originals.articles.first { selection = .article(article.id) }
        else if let capture = originals.captures.first { selection = .capture(capture.id) }
        else if let video = originals.videos.first { selection = .video(video.id) }
    }

    private func chooseCapture(kind: OriginalCaptureKind) {
        let panel = NSOpenPanel()
        panel.title = kind == .photo ? "选择照片" : "选择截图"
        panel.prompt = "引用"
        panel.allowedContentTypes = [.image]
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        captureDraft = OriginalCapture(id: UUID().uuidString, kind: kind,
            path: url.standardizedFileURL.path, title: url.deletingPathExtension().lastPathComponent)
    }

    private func createVideo() {
        videoDraft = ExternalVideoReference(id: UUID().uuidString, title: "", url: "")
    }

    private func remove(_ item: OriginalSelection) {
        let removed: Bool
        switch item {
        case .capture(let id): removed = model.removeOriginalCapture(id: id)
        case .video(let id): removed = model.removeOriginalVideo(id: id)
        case .article: removed = false
        }
        guard removed else {
            removalError = model.errorMessage ?? "未能移除这条原件索引。"
            model.errorMessage = nil
            return
        }
        pendingDeletion = nil
        selection = nil
        selectFirstItemIfNeeded()
    }

    private func deletionMessage(_ item: OriginalSelection) -> String {
        switch item {
        case .capture: "只移除工作台中的路径引用，不删除本机照片或截图。"
        case .video: "只移除工作台中的视频链接与时间点笔记。"
        case .article: "文章原件保持只读。"
        }
    }
}

private struct OriginalCaptureEditor: View {
    @EnvironmentObject private var model: WorkbenchModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: OriginalCapture
    @State private var inlineError: String?
    let save: (OriginalCapture) -> String?

    init(capture: OriginalCapture, save: @escaping (OriginalCapture) -> String?) {
        _draft = State(initialValue: capture)
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("照片或截图").font(model.titleFont(22).weight(.semibold))
            Picker("类型", selection: Binding(
                get: { draft.kind.rawValue },
                set: { draft.kind = OriginalCaptureKind(rawValue: $0) ?? .photo }
            )) {
                Text("照片").tag(OriginalCaptureKind.photo.rawValue)
                Text("截图").tag(OriginalCaptureKind.screenshot.rawValue)
            }
            TextField("标题（可选）", text: optional($draft.title))
            HStack {
                TextField("本机文件路径", text: $draft.path).textFieldStyle(.roundedBorder)
                Button("重新选择…", action: chooseFile)
            }
            if let inlineError {
                Label(inlineError, systemImage: "exclamationmark.triangle.fill")
                    .font(model.bodyFont(12)).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("取消", action: dismiss.callAsFunction).keyboardShortcut(.cancelAction)
                Button("保存") { inlineError = save(draft) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20).frame(width: 520).background(model.palette.canvas)
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { draft.path = url.standardizedFileURL.path }
    }
}

private struct OriginalVideoEditor: View {
    @EnvironmentObject private var model: WorkbenchModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ExternalVideoReference
    @State private var timecode = ""
    @State private var timepointNote = ""
    @State private var inlineError: String?
    let save: (ExternalVideoReference) -> String?

    init(video: ExternalVideoReference, save: @escaping (ExternalVideoReference) -> String?) {
        _draft = State(initialValue: video)
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("外链视频").font(model.titleFont(22).weight(.semibold))
            TextField("标题", text: $draft.title)
            TextField("https://…", text: $draft.url)
            TextField("封面链接（可选）", text: optional($draft.cover))
            Divider()
            Text("时间点笔记").font(model.titleFont(16).weight(.semibold))
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(draft.timepoints.indices, id: \.self) { index in
                        HStack(alignment: .firstTextBaseline) {
                            TextField("秒", value: $draft.timepoints[index].seconds, format: .number)
                                .frame(width: 86)
                            TextField("时间点笔记", text: $draft.timepoints[index].note)
                            Button("移除", role: .destructive) { draft.timepoints.remove(at: index) }
                        }
                    }
                }
            }
            .frame(maxHeight: 180)
            HStack {
                TextField("时间，如 01:24", text: $timecode).frame(width: 120)
                TextField("此处发生了什么", text: $timepointNote)
                Button("添加", action: addTimepoint)
            }
            if let inlineError {
                Label(inlineError, systemImage: "exclamationmark.triangle.fill")
                    .font(model.bodyFont(12)).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("取消", action: dismiss.callAsFunction).keyboardShortcut(.cancelAction)
                Button("保存", action: submitSave)
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || draft.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20).frame(width: 580).background(model.palette.canvas)
    }

    private func addTimepoint() {
        guard let seconds = Self.seconds(from: timecode),
              !timepointNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            inlineError = "时间可写秒数或 mm:ss，笔记不能为空。"
            return
        }
        draft.timepoints.append(VideoTimepointNote(seconds: seconds, note: timepointNote))
        draft.timepoints.sort { $0.seconds < $1.seconds }
        timecode = ""
        timepointNote = ""
        inlineError = nil
    }

    private func submitSave() {
        if !timecode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !timepointNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addTimepoint()
            guard inlineError == nil else { return }
        }
        inlineError = save(draft)
    }

    static func seconds(from value: String) -> Double? {
        let parts = value.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":", omittingEmptySubsequences: false)
        let seconds: Double?
        if parts.count == 1 { seconds = Double(parts[0]) }
        else if parts.count == 2, let minutes = Double(parts[0]), minutes >= 0, minutes.rounded() == minutes,
                let remainder = Double(parts[1]), remainder >= 0, remainder < 60 {
            seconds = minutes * 60 + remainder
        } else { seconds = nil }
        guard let seconds, seconds.isFinite, seconds >= 0 else { return nil }
        return seconds
    }
}

private func optional(_ value: Binding<String?>) -> Binding<String> {
    Binding(get: { value.wrappedValue ?? "" }, set: { value.wrappedValue = $0.isEmpty ? nil : $0 })
}
