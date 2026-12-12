import MKTHOTCore
import SwiftUI

enum HistoricalAnnotationIndex {
    static func revisions(
        caseID: String,
        currentRevision: String,
        notes: [FigureNote],
        highlights: [TextHighlight],
        drafts: [ReaderNoteDraft]
    ) -> [String] {
        Set(notes.filter { $0.caseId == caseID && $0.caseRevision != currentRevision }.map(\.caseRevision)
            + highlights.filter { $0.caseId == caseID && $0.caseRevision != currentRevision }.map(\.caseRevision)
            + drafts.filter { $0.caseID == caseID && $0.revision != currentRevision }.compactMap(\.revision))
            .sorted()
    }
}

struct HistoricalAnnotations: View {
    @EnvironmentObject private var model: WorkbenchModel
    let researchCase: ResearchCase

    private var currentRevision: String {
        (try? researchCase.anchorRevision()) ?? researchCase.revision ?? "unknown"
    }

    private var oldNotes: [FigureNote] {
        model.workspace.figureNotes.filter {
            $0.caseId == researchCase.id && $0.caseRevision != currentRevision
        }
    }

    private var oldHighlights: [TextHighlight] {
        model.workspace.textHighlights.filter {
            $0.caseId == researchCase.id && $0.caseRevision != currentRevision
        }
    }

    private var oldDrafts: [ReaderNoteDraft] {
        model.readerDrafts.historicalNotes(caseID: researchCase.id, currentRevision: currentRevision)
            .filter { draft in
                !oldNotes.contains {
                    $0.id == draft.id && $0.text == draft.text && $0.pin == draft.pin
                }
            }
    }

    private var revisions: [String] {
        HistoricalAnnotationIndex.revisions(
            caseID: researchCase.id,
            currentRevision: currentRevision,
            notes: model.workspace.figureNotes,
            highlights: model.workspace.textHighlights,
            drafts: oldDrafts)
    }

    var body: some View {
        if !revisions.isEmpty {
            DisclosureGroup("历史版本批注 · \(oldNotes.count + oldHighlights.count + oldDrafts.count)") {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(revisions, id: \.self) { revision in
                        revisionBlock(revision)
                    }
                }
                .padding(.top, 9)
            }
            .font(model.bodyFont(12))
            .padding(.top, 8)
        }
    }

    private func revisionBlock(_ revision: String) -> some View {
        let notes = oldNotes.filter { $0.caseRevision == revision }
        let highlights = oldHighlights.filter { $0.caseRevision == revision }
        let drafts = oldDrafts.filter { $0.revision == revision }
        let snapshot = model.workspace.snapshots.first {
            $0.record.id == researchCase.id && (try? $0.record.anchorRevision()) == revision
        }
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text("版本 \(revision)")
                    .font(model.titleFont(16).weight(.semibold))
                Spacer()
                Text(snapshot.map(snapshotLabel) ?? "未找到对应案例快照")
                    .font(model.monoFont(9))
                    .foregroundStyle(model.palette.muted)
            }
            if let snapshot {
                snapshotSummary(snapshot, notes: notes, highlights: highlights, drafts: drafts)
            }
            ForEach(notes) { note in
                readOnlyRow(
                    heading: snapshot?.record.visualReferences.first(where: { $0.asset == note.asset })?.label
                        ?? note.asset,
                    body: note.text.isEmpty ? "空白批注" : note.text,
                    meta: note.withdrawn ? "图上批注 · 已撤回 · \(note.updatedAt)" : "图上批注 · \(note.updatedAt)")
            }
            ForEach(highlights) { highlight in
                readOnlyRow(
                    heading: "“\(highlight.quote)”",
                    body: highlight.comment.isEmpty ? "无附加评论" : highlight.comment,
                    meta: "正文批注 · 第 \(highlight.sectionIndex + 1) 节\(highlight.withdrawn ? " · 已撤回" : "")")
            }
            ForEach(drafts) { draft in
                readOnlyRow(
                    heading: snapshot?.record.visualReferences.first(where: { $0.asset == draft.asset })?.label
                        ?? draft.asset,
                    body: draft.text.isEmpty ? "未填写的图钉草稿" : draft.text,
                    meta: "未提交图钉草稿 · 只读保留")
            }
        }
        .padding(12)
        .background(model.palette.canvas)
        .overlay { Rectangle().stroke(model.palette.line, lineWidth: 1) }
    }

    private func snapshotSummary(
        _ snapshot: CaseSnapshot,
        notes: [FigureNote],
        highlights: [TextHighlight],
        drafts: [ReaderNoteDraft]
    ) -> some View {
        let assets = Set(notes.map(\.asset) + drafts.map(\.asset) + highlights.compactMap(\.linkedAsset))
        let references = snapshot.record.visualReferences.filter { assets.contains($0.asset) }
        let sectionIndices = Set(highlights.map(\.sectionIndex)).sorted()
        return DisclosureGroup("对照案例快照 · \(snapshot.record.title)") {
            VStack(alignment: .leading, spacing: 7) {
                Text(snapshot.record.question)
                    .font(model.bodyFont(11).weight(.medium))
                    .textSelection(.enabled)
                ForEach(references, id: \.asset) { reference in
                    Text("对应图注 · \(reference.label)")
                        .font(model.bodyFont(11).weight(.medium))
                    if !reference.observation.isEmpty {
                        Text(reference.observation)
                            .font(model.bodyFont(11))
                            .textSelection(.enabled)
                    }
                }
                ForEach(sectionIndices, id: \.self) { sectionIndex in
                    if snapshot.record.sections.indices.contains(sectionIndex) {
                        let section = snapshot.record.sections[sectionIndex]
                        VStack(alignment: .leading, spacing: 3) {
                            Text("旧版第 \(sectionIndex + 1) 节 · \(section.title)")
                                .font(model.bodyFont(11).weight(.medium))
                            Text(section.paragraphs.joined(separator: "\n\n"))
                                .font(model.bodyFont(11))
                                .textSelection(.enabled)
                        }
                    }
                }
                Text(snapshot.capturedAt)
                    .font(model.monoFont(9))
                    .foregroundStyle(model.palette.muted)
            }
            .padding(.top, 6)
        }
        .font(model.bodyFont(11))
    }

    private func readOnlyRow(heading: String, body: String, meta: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(heading).font(model.bodyFont(12).weight(.medium))
            Text(body).font(model.bodyFont(12)).textSelection(.enabled)
            Text(meta).font(model.monoFont(9)).foregroundStyle(model.palette.muted)
        }
        .padding(.leading, 10)
        .overlay(alignment: .leading) {
            Rectangle().fill(model.palette.accent).frame(width: 2)
        }
    }

    private func snapshotLabel(_ snapshot: CaseSnapshot) -> String {
        switch snapshot.reason {
        case .revised: "案例升版快照"
        case .removed: "案例移除快照"
        }
    }
}
