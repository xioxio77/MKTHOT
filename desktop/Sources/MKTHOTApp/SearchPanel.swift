import MKTHOTCore
import SwiftUI

struct WorkbenchHit: Identifiable {
    enum Target {
        case article(String)
        case figure(String, String)
        case note(FigureNote)
        case highlight(TextHighlight)
        case brainstorm(Brainstorm)
        case original(OriginalSelection)
        case topic(String)
        case collectedItem(CollectedItem)
        case candidate(ObsidianCandidate)
    }
    let id: String
    let kind: String
    let title: String
    let excerpt: String
    let target: Target
}

extension WorkbenchModel {
    func search(_ query: String) -> [WorkbenchHit] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        var hits: [WorkbenchHit] = []
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        func add(id: String, kind: String, title: String, fields: [String], target: WorkbenchHit.Target) {
            let content = ([title] + fields).joined(separator: "\n")
            guard words.allSatisfy({ content.range(of: $0, options: options) != nil }) else { return }
            let field = fields.first { field in words.contains { field.range(of: $0, options: options) != nil } }
                ?? fields.first ?? ""
            let range = words.compactMap { field.range(of: $0, options: options) }.first
            let start = range.flatMap { field.index($0.lowerBound, offsetBy: -18, limitedBy: field.startIndex) } ?? field.startIndex
            let excerpt = (start == field.startIndex ? "" : "…") + field[start...].prefix(170)
            hits.append(WorkbenchHit(id: id, kind: kind, title: title, excerpt: String(excerpt), target: target))
        }
        for item in cases {
            let sections = item.sections.flatMap { [$0.title] + $0.paragraphs }
            let channels = item.channels.flatMap { [$0.channel, $0.finding] }
            let sources = item.sources.flatMap { [$0.title, $0.publisher, $0.note] }
            let metadata = [item.valueType, item.evidenceBoundary].compactMap { $0 }
            var caseFields: [String] = [item.dek, item.question]
            caseFields.append(contentsOf: sections)
            caseFields.append(contentsOf: item.themes ?? [])
            caseFields.append(contentsOf: item.openQuestions)
            caseFields.append(contentsOf: channels)
            caseFields.append(contentsOf: sources)
            caseFields.append(contentsOf: metadata)
            add(id: "case:" + item.id, kind: "案例", title: item.title,
                fields: caseFields,
                target: .article(item.id))
            for figure in item.visualReferences {
                add(id: "figure:\(item.id):\(figure.asset)", kind: "图注", title: figure.label,
                    fields: [figure.observation, item.title], target: .figure(item.id, figure.asset))
            }
        }
        let titles = Dictionary(uniqueKeysWithValues: cases.map { ($0.id, $0.title) })
        for note in workspace.figureNotes where !note.withdrawn {
            add(id: "note:" + note.id, kind: "旁批", title: titles[note.caseId] ?? note.caseId,
                fields: [note.text], target: .note(note))
        }
        for mark in workspace.textHighlights where !mark.withdrawn {
            add(id: "highlight:" + mark.id, kind: "正文批注", title: titles[mark.caseId] ?? mark.caseId,
                fields: [mark.quote, mark.comment], target: .highlight(mark))
        }
        for idea in workspace.brainstorms where !idea.withdrawn {
            add(id: "idea:" + idea.id, kind: "脑暴", title: idea.title, fields: [idea.bodyMarkdown], target: .brainstorm(idea))
        }
        for article in workspace.originals.articles {
            let learning = article.learning.map { [$0.question] + $0.mechanisms } ?? []
            var articleFields: [String] = article.body
            articleFields.append(contentsOf: article.themes)
            articleFields.append(contentsOf: learning)
            articleFields.append(contentsOf: [article.whyWorth, article.value, article.boundary].compactMap { $0 })
            add(id: "original-article:" + article.id, kind: "个人文章", title: article.title,
                fields: articleFields,
                target: .original(.article(article.id)))
        }
        for capture in workspace.originals.captures {
            let title = capture.title ?? URL(fileURLWithPath: capture.path).lastPathComponent
            add(id: "original-capture:" + capture.id,
                kind: capture.kind == .photo ? "个人照片" : "个人截图", title: title,
                fields: [Optional(capture.path), capture.capturedAt].compactMap { $0 },
                target: .original(.capture(capture.id)))
        }
        for video in workspace.originals.videos {
            let notes = video.timepoints.flatMap { [OriginalVideoView.timecode($0.seconds), $0.note] }
            add(id: "original-video:" + video.id, kind: "个人视频", title: video.title,
                fields: [Optional(video.url), video.cover].compactMap { $0 } + notes,
                target: .original(.video(video.id)))
        }
        for topic in workspace.topics {
            add(id: "topic:" + topic.id, kind: "专题", title: topic.title,
                fields: [topic.question, topic.brainstormMarkdown] + topic.pairs.map(\.judgment),
                target: .topic(topic.id))
        }
        for item in workspace.collectedItems where !item.withdrawn {
            add(id: "collected:" + item.itemId, kind: "手机收件",
                title: titles[item.caseId] ?? item.caseId,
                fields: [item.note, Optional(item.kind.inboxLabel), Optional(item.kind.rawValue), item.figureNumber.map { "图 \($0)" }]
                    .compactMap { $0 },
                target: .collectedItem(item))
        }
        for candidate in workspace.obsidianCandidates {
            add(id: "candidate:" + candidate.id, kind: "沉淀候选", title: candidate.title,
                fields: [candidate.bodyMarkdown] + candidate.caseIds.compactMap { titles[$0] },
                target: .candidate(candidate))
        }
        return hits
    }
}

struct SearchPanel: View {
    @EnvironmentObject private var model: WorkbenchModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var detail: String?
    @State private var presentedOriginal: OriginalSelection?
    @State private var presentedCandidate: ObsidianCandidate?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("搜索工作台").font(model.titleFont(24))
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(.bottom, 14)
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(model.palette.accent)
                TextField("搜索案例、个人原件、专题、收件或候选", text: $query)
                    .textFieldStyle(.plain).focused($focused)
                    .onSubmit { if let hit = model.search(query).first { open(hit) } }
            }
            .padding(10).background(model.palette.surface)
            .overlay(Rectangle().strokeBorder(model.palette.line))
            if let detail {
                ScrollView {
                    Text(detail).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 14)
                }
                Button("返回结果") { self.detail = nil }
            } else {
                results
            }
        }
        .padding(20).frame(width: 540, height: 410, alignment: .topLeading)
        .font(model.bodyFont()).foregroundStyle(model.palette.ink).background(model.palette.canvas)
        .onAppear { focused = true }
        .onChange(of: query) { _ in detail = nil }
        .sheet(item: $presentedCandidate) { candidate in
            CandidateEditorView(candidate: candidate).environmentObject(model)
        }
        .sheet(item: $presentedOriginal) { selection in
            PersonalOriginalsView(initialSelection: selection).environmentObject(model)
        }
    }

    private var results: some View {
        let hits = model.search(query)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if hits.isEmpty && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("没有找到“\(query)”").foregroundStyle(model.palette.muted).padding(.vertical, 16)
                }
                ForEach(hits) { hit in
                    Button { open(hit) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(hit.kind).font(model.bodyFont(11)).foregroundStyle(model.palette.accent)
                                .frame(width: 52, alignment: .leading)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(hit.title).font(model.bodyFont(14).weight(.medium))
                                Text(hit.excerpt).lineLimit(2).font(model.bodyFont(12)).foregroundStyle(model.palette.muted)
                            }
                            Spacer()
                        }.padding(.vertical, 9).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Rectangle().fill(model.palette.line).frame(height: 1)
                }
            }
        }
    }

    private func open(_ hit: WorkbenchHit) {
        switch hit.target {
        case .article(let id): model.selectCase(id)
        case .figure(let id, let asset): model.selectCase(id, asset: asset)
        case .note(let note):
            guard let item = model.cases.first(where: { $0.id == note.caseId }),
                  (try? item.anchorRevision()) == note.caseRevision,
                  item.visualReferences.contains(where: { $0.asset == note.asset })
            else { detail = "已存旁批 · \(note.caseRevision)\n\n" + note.text; return }
            model.selectCase(item.id, asset: note.asset)
            model.readerTab = .notes
            model.focusedNoteID = note.id
        case .highlight(let mark):
            guard model.openTextHighlight(mark) else {
                detail = "已存正文批注 · \(mark.caseRevision)\n\n" + [mark.quote, mark.comment].joined(separator: "\n\n")
                return
            }
        case .brainstorm(let idea):
            guard model.cases.contains(where: { idea.caseIds.contains($0.id) }) else {
                detail = idea.title + "\n\n" + idea.bodyMarkdown
                return
            }
            model.openBrainstorm(idea)
        case .original(let selection):
            presentedOriginal = selection
            return
        case .topic(let id): model.openTopic(id)
        case .collectedItem(let item):
            model.showCollectedItem(item)
            if let error = model.errorMessage {
                detail = [error, item.note ?? ""].joined(separator: "\n\n")
                model.errorMessage = nil
                return
            }
        case .candidate(let candidate):
            presentedCandidate = candidate
            return
        }
        model.inDarkroom = false
        dismiss()
    }
}
