import MKTHOTCore
import SwiftUI

extension WorkbenchModel {
    @discardableResult
    func saveHighlight(_ value: TextHighlight) -> Bool {
        mutate { try store.upsertTextHighlight(value) }
    }

    @discardableResult
    func setHighlightWithdrawn(_ withdrawn: Bool, highlightID: String) -> Bool {
        mutate {
            if withdrawn { try store.withdrawTextHighlight(id: highlightID) }
            else { try store.restoreTextHighlight(id: highlightID) }
        }
    }
}

struct TextHighlightEditor: View {
    @EnvironmentObject private var model: WorkbenchModel
    @Environment(\.dismiss) private var dismiss
    let researchCase: ResearchCase
    let sectionIndex: Int
    let quote: String
    let occurrence: Int
    let existing: TextHighlight?
    @State private var comment: String
    @State private var linkedAsset: String?
    @State private var saveFailed = false

    init(researchCase: ResearchCase, sectionIndex: Int, quote: String, occurrence: Int,
         existing: TextHighlight?) {
        self.researchCase = researchCase
        self.sectionIndex = sectionIndex
        self.quote = quote
        self.occurrence = occurrence
        self.existing = existing
        _comment = State(initialValue: existing?.comment ?? "")
        _linkedAsset = State(initialValue: existing?.linkedAsset)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(existing == nil ? "附正文批注" : "编辑正文批注").font(model.titleFont(21))
                Spacer()
                if let existing {
                    Button("回到原文", systemImage: "arrow.turn.up.left") {
                        if model.openTextHighlight(existing) { dismiss() }
                    }.buttonStyle(.plain)
                }
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(18)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("“\(quote)”").font(model.bodyFont(13)).foregroundStyle(model.palette.muted)
                        .textSelection(.enabled).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(model.palette.stamp)
                    TextField("写下判断、疑问或可复用的启发…", text: $comment, axis: .vertical)
                        .lineLimit(7...).textFieldStyle(.plain).padding(12)
                        .background(model.palette.canvas).overlay { Rectangle().stroke(model.palette.line) }
                    if !researchCase.visualReferences.isEmpty {
                        Picker("关联原图", selection: $linkedAsset) {
                            Text("不关联原图").tag(String?.none)
                            ForEach(Array(researchCase.visualReferences.enumerated()), id: \.element.asset) { index, figure in
                                Text("图 \(String(format: "%02d", index + 1)) · \(figure.label)").tag(Optional(figure.asset))
                            }
                        }
                    }
                    if let existing, !existing.withdrawn, existing.comment == comment, existing.linkedAsset == linkedAsset {
                        let excerpt = quote.components(separatedBy: .newlines).map { "> " + $0 }.joined(separator: "\n")
                        ReaderAnnotationActions(caseID: researchCase.id, title: "《\(researchCase.title)》· 第 \(sectionIndex + 1) 节",
                            bodyMarkdown: comment.isEmpty ? excerpt : excerpt + "\n\n" + comment)
                    }
                    if let existing, !existing.editHistory.isEmpty {
                        DisclosureGroup("编辑留痕 · \(existing.editHistory.count)") {
                            ForEach(Array(existing.editHistory.enumerated()), id: \.offset) { _, edit in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(edit.text.isEmpty ? "空白批注" : edit.text).font(model.bodyFont(12))
                                    Text("\(edit.withdrawn ? "已撤回" : "有效") · \(edit.updatedAt)")
                                        .font(model.monoFont(9)).foregroundStyle(model.palette.muted)
                                }.padding(.top, 7)
                            }
                        }
                    }
                    if saveFailed { Text("保存失败，当前输入仍保留。").foregroundStyle(.red) }
                }.padding(18)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                if let existing {
                    Button(existing.withdrawn ? "恢复批注" : "撤回批注") {
                        saveFailed = !model.setHighlightWithdrawn(!existing.withdrawn, highlightID: existing.id)
                        if !saveFailed { dismiss() }
                    }.buttonStyle(.plain).foregroundStyle(model.palette.muted)
                }
                Spacer()
                Text("⌘S").font(model.monoFont(9)).foregroundStyle(model.palette.muted)
                Button("保存", action: save).keyboardShortcut("s", modifiers: .command)
                    .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
            }.padding(.horizontal, 18).frame(height: 54).background(model.palette.surface)
                .overlay(alignment: .top) { Rectangle().fill(model.palette.line).frame(height: 1) }
        }
        .frame(minWidth: 480, minHeight: 390).background(model.palette.surface)
    }

    private func save() {
        let value = TextHighlight(
            id: existing?.id ?? UUID().uuidString,
            caseId: researchCase.id,
            caseRevision: (try? researchCase.anchorRevision()) ?? researchCase.revision ?? "unknown",
            sectionIndex: sectionIndex,
            quote: quote,
            occurrence: occurrence,
            comment: comment,
            linkedAsset: linkedAsset,
            editHistory: existing?.editHistory ?? [],
            withdrawn: existing?.withdrawn ?? false,
            updatedAt: WorkbenchTime.now()
        )
        saveFailed = !model.saveHighlight(value)
        if !saveFailed { dismiss() }
    }
}
