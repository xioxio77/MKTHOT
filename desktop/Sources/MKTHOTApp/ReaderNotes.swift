import AppKit
import MKTHOTCore
import SwiftUI

struct ReaderNotesTab: View {
    @EnvironmentObject private var model: WorkbenchModel
    let researchCase: ResearchCase
    @ObservedObject var drafts: ReaderDrafts
    @State private var editingHighlight: TextHighlight?

    private var asset: String? { model.selectedAsset }
    private var savedNotes: [FigureNote] {
        guard let asset else { return [] }
        let revision = try? researchCase.anchorRevision()
        return model.workspace.figureNotes.filter {
            $0.caseId == researchCase.id && $0.caseRevision == revision && $0.asset == asset
        }
    }

    private var unsavedDrafts: [ReaderNoteDraft] {
        guard let asset else { return [] }
        let savedIDs = Set(savedNotes.map(\.id))
        return drafts.notes(
            caseID: researchCase.id, asset: asset,
            revision: try? researchCase.anchorRevision())
            .filter { !savedIDs.contains($0.id) }
    }

    private var focusedSavedNote: FigureNote? {
        savedNotes.first { $0.id == model.focusedNoteID }
    }

    private var focusedDraft: ReaderNoteDraft? {
        guard let asset, let id = model.focusedNoteID else { return nil }
        return drafts.notes(caseID: researchCase.id, asset: asset, revision: try? researchCase.anchorRevision())
            .first { $0.id == id }
    }

    private var highlights: [TextHighlight] {
        let revision = try? researchCase.anchorRevision()
        return model.workspace.textHighlights.filter {
            $0.caseId == researchCase.id && $0.caseRevision == revision
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let asset, let noteID = model.focusedNoteID,
                focusedSavedNote != nil || focusedDraft != nil
            {
                ReaderNoteEditor(
                    researchCase: researchCase,
                    asset: asset,
                    noteID: noteID,
                    savedNote: focusedSavedNote,
                    initialDraft: focusedDraft
                )
                .id(noteID)
            } else {
                ReaderNotesList(researchCase: researchCase, notes: savedNotes, drafts: unsavedDrafts,
                    highlights: highlights, editHighlight: { editingHighlight = $0 })
                    .id(model.focusedCollectedItemID)
            }
        }
        .sheet(item: $editingHighlight) { value in
            TextHighlightEditor(researchCase: researchCase, sectionIndex: value.sectionIndex,
                quote: value.quote, occurrence: value.occurrence, existing: value)
                .environmentObject(model)
        }
    }
}

private struct ReaderNotesList: View {
    @EnvironmentObject private var model: WorkbenchModel
    let researchCase: ResearchCase
    let notes: [FigureNote]
    let drafts: [ReaderNoteDraft]
    let highlights: [TextHighlight]
    let editHighlight: (TextHighlight) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                HistoricalAnnotations(researchCase: researchCase)
                MobileCaseInbox(researchCase: researchCase)
                if notes.isEmpty && drafts.isEmpty && highlights.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "mappin.and.ellipse").font(.system(size: 26))
                        Text("当前版本还没有批注").font(model.titleFont(18))
                        Text(researchCase.visualReferences.isEmpty
                             ? "在正文段落下方点“附正文批注 / 摘录引用”。"
                             : "点原图落钉，也可以在正文段落下方添加批注。")
                            .font(model.bodyFont(12))
                            .foregroundStyle(model.palette.muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 260)
                }
                ForEach(Array(notes.enumerated()), id: \.element.id) { offset, note in
                    Button {
                        model.readerDrafts.prepare(note: note)
                        model.focusedNoteID = note.id
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            ZStack {
                                Rectangle()
                                    .fill(model.palette.royal)
                                    .frame(width: 24, height: 24)
                                    .rotationEffect(.degrees(45))
                                Text(String(format: "%02d", offset + 1))
                                    .font(model.monoFont(9))
                                    .foregroundStyle(.white)
                            }
                            .frame(width: 32, height: 32)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(note.text.isEmpty ? "空白批注" : note.text)
                                    .font(model.bodyFont(13))
                                    .foregroundStyle(note.withdrawn ? model.palette.muted : model.palette.ink)
                                    .lineLimit(3)
                                Text(note.withdrawn ? "已撤回 · \(note.updatedAt)" : note.updatedAt)
                                    .font(model.monoFont(9))
                                    .foregroundStyle(model.palette.muted)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(model.palette.canvas)
                        .overlay { Rectangle().stroke(model.palette.line, lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                }
                ForEach(Array(drafts.enumerated()), id: \.element.id) { offset, note in
                    Button {
                        model.focusedNoteID = note.id
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Text(String(format: "%02d", notes.count + offset + 1))
                                .font(model.monoFont(9))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(model.palette.accent)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(note.text.isEmpty ? "未保存批注" : note.text)
                                    .font(model.bodyFont(13))
                                    .foregroundStyle(model.palette.ink)
                                    .lineLimit(3)
                                Text("草稿 · 已按图片暂存")
                                    .font(model.monoFont(9))
                                    .foregroundStyle(model.palette.accent)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(model.palette.stamp)
                        .overlay { Rectangle().stroke(model.palette.accent, lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                }
                if !highlights.isEmpty {
                    Text("正文批注").font(model.titleFont(17)).padding(.top, 8)
                    ForEach(highlights) { highlight in
                        Button { editHighlight(highlight) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("“\(highlight.quote)”").font(model.bodyFont(12)).lineLimit(3)
                                    .foregroundStyle(highlight.withdrawn ? model.palette.muted : model.palette.ink)
                                if !highlight.comment.isEmpty {
                                    Text(highlight.comment).font(model.bodyFont(12)).lineLimit(2)
                                        .foregroundStyle(model.palette.muted)
                                }
                                HStack {
                                    Text("第 \(highlight.sectionIndex + 1) 节")
                                    if highlight.linkedAsset != nil { Text("· 已关联原图") }
                                    if highlight.withdrawn { Text("· 已撤回") }
                                }.font(model.monoFont(9)).foregroundStyle(model.palette.accent)
                            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                                .background(model.palette.canvas).overlay { Rectangle().stroke(model.palette.line) }
                        }.buttonStyle(.plain)
                    }
                }
            }
            .padding(18)
        }
    }
}

private struct ReaderNoteEditor: View {
    @EnvironmentObject private var model: WorkbenchModel
    let researchCase: ResearchCase
    let asset: String
    let noteID: String
    let savedNote: FigureNote?
    let initialDraft: ReaderNoteDraft?
    @State private var text: String
    @State private var saveFailed = false

    init(
        researchCase: ResearchCase,
        asset: String,
        noteID: String,
        savedNote: FigureNote?,
        initialDraft: ReaderNoteDraft?
    ) {
        self.researchCase = researchCase
        self.asset = asset
        self.noteID = noteID
        self.savedNote = savedNote
        self.initialDraft = initialDraft
        _text = State(initialValue: initialDraft?.text ?? savedNote?.text ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("返回批注列表", systemImage: "chevron.left", action: closeEditor)
                    .buttonStyle(.plain)
                Spacer()
                if let savedNote {
                    Text("历史 \(savedNote.editHistory.count) 次")
                        .font(model.monoFont(9))
                        .foregroundStyle(model.palette.muted)
                }
            }
            .padding(14)
            .overlay(alignment: .bottom) { Rectangle().fill(model.palette.line).frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("图上批注")
                        .font(model.titleFont(21))
                    TextField("写下这处画面值得记住的细节…", text: textBinding, axis: .vertical)
                        .font(model.bodyFont())
                        .lineLimit(10...)
                        .textFieldStyle(.plain)
                        .padding(14)
                        .background(model.palette.canvas)
                        .overlay { Rectangle().stroke(model.palette.line, lineWidth: 1) }
                    if let savedNote, savedNote.text != text {
                        Button("放弃草稿") {
                            model.discardNote(caseID: researchCase.id, asset: asset, noteID: noteID)
                        }.help("保留上次已保存的批注")
                    }
                    if let savedNote, !savedNote.withdrawn, !savedNote.text.isEmpty, savedNote.text == text {
                        let label = researchCase.visualReferences.first { $0.asset == asset }?.label ?? asset
                        ReaderAnnotationActions(caseID: researchCase.id,
                            title: "《\(researchCase.title)》· \(label)", bodyMarkdown: savedNote.text)
                    }
                    if let savedNote, !savedNote.editHistory.isEmpty {
                        DisclosureGroup("编辑留痕") {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(Array(savedNote.editHistory.enumerated()), id: \.offset) { _, edit in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(edit.text.isEmpty ? "空白版本" : edit.text)
                                            .font(model.bodyFont(12))
                                            .foregroundStyle(model.palette.ink)
                                        Text(edit.updatedAt)
                                            .font(model.monoFont(9))
                                            .foregroundStyle(model.palette.muted)
                                    }
                                }
                            }
                            .padding(.top, 8)
                        }
                        .font(model.bodyFont(12))
                    }
                    if saveFailed {
                        Text("保存失败，草稿仍保留在当前会话。")
                            .font(model.bodyFont(11))
                            .foregroundStyle(.red)
                    }
                }
                .padding(20)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 12) {
                if let savedNote {
                    Button(savedNote.withdrawn ? "恢复批注" : "撤回批注") {
                        saveFailed = !model.setWithdrawn(!savedNote.withdrawn, noteID: savedNote.id)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(model.palette.muted)
                } else {
                    Button("放弃草稿") {
                        model.discardNote(caseID: researchCase.id, asset: asset, noteID: noteID)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(model.palette.muted)
                }
                Spacer()
                Text("⌘S")
                    .font(model.monoFont(9))
                    .foregroundStyle(model.palette.muted)
                Button("保存", action: save)
                    .keyboardShortcut("s", modifiers: .command)
                    .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
            }
            .padding(.horizontal, 16)
            .frame(height: 54)
            .background(model.palette.surface)
            .overlay(alignment: .top) { Rectangle().fill(model.palette.line).frame(height: 1) }
        }
        .onAppear(perform: prepareDraft)
    }

    private var textBinding: Binding<String> {
        Binding(
            get: { text },
            set: { value in
                text = value
                model.readerDrafts.updateNote(
                    caseID: researchCase.id, asset: asset, noteID: noteID, text: value)
            })
    }

    private func prepareDraft() {
        if let savedNote { model.readerDrafts.prepare(note: savedNote) }
    }

    private func closeEditor() {
        model.focusedNoteID = nil
    }

    private func save() {
        model.readerDrafts.updateNote(
            caseID: researchCase.id, asset: asset, noteID: noteID, text: text)
        let draft = model.readerDrafts.note(caseID: researchCase.id, asset: asset, noteID: noteID)
        let pin = draft?.pin ?? savedNote?.pin
        let note = FigureNote(
            id: noteID,
            caseId: researchCase.id,
            caseRevision: (try? researchCase.anchorRevision()) ?? researchCase.revision ?? "unknown",
            asset: asset,
            pin: pin,
            text: text,
            editHistory: savedNote?.editHistory ?? [],
            withdrawn: savedNote?.withdrawn ?? false,
            updatedAt: WorkbenchTime.now()
        )
        saveFailed = !model.saveNote(note)
        if !saveFailed { model.readerDrafts.prepare(note: note) }
    }
}
