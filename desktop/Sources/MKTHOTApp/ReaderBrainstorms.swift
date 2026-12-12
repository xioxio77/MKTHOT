import AppKit
import MKTHOTCore
import SwiftUI

struct ReaderBrainstormTab: View {
    @EnvironmentObject private var model: WorkbenchModel
    let researchCase: ResearchCase

    @ObservedObject var drafts: ReaderDrafts

    private var ideas: [Brainstorm] {
        model.workspace.brainstorms.filter { $0.caseIds.contains(researchCase.id) }
    }

    private var unsavedIdeas: [ReaderBrainstormDraft] {
        let savedIDs = Set(ideas.map(\.id))
        return drafts.brainstorms(caseID: researchCase.id)
            .filter { !savedIDs.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 7) {
                    ForEach(ideas) { idea in
                        Button(idea.title.isEmpty ? "未命名随想" : idea.title) {
                            prepare(idea)
                            model.focusedBrainstormID = idea.id
                        }
                        .buttonStyle(ReaderToolbarButtonStyle(
                            active: model.focusedBrainstormID == idea.id,
                            accent: model.palette.royal
                        ))
                    }
                    ForEach(unsavedIdeas, id: \.id) { draft in
                        Button(draft.title.isEmpty ? "未命名草稿" : draft.title) {
                            model.focusedBrainstormID = draft.id
                        }
                        .buttonStyle(ReaderToolbarButtonStyle(
                            active: model.focusedBrainstormID == draft.id,
                            accent: model.palette.royal
                        ))
                        .accessibilityLabel("草稿，\(draft.title.isEmpty ? "未命名随想" : draft.title)")
                    }
                    Button("新建随想", systemImage: "plus", action: createIdea)
                        .buttonStyle(.plain)
                        .foregroundStyle(model.palette.accent)
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden)
            .frame(height: 44)
            .overlay(alignment: .bottom) { Rectangle().fill(model.palette.line).frame(height: 1) }

            if let id = model.focusedBrainstormID,
                let draft = drafts.brainstorm(id: id)
            {
                ReaderBrainstormEditor(initialDraft: draft, drafts: drafts)
                    .id(id)
            } else {
                VStack(spacing: 8) {
                    Text("把联想先留下").font(model.titleFont(19))
                    Button("新建随想", action: createIdea)
                        .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear(perform: selectInitialIdea)
        .onChange(of: model.focusedBrainstormID) { id in
            guard let id, drafts.brainstorm(id: id) == nil,
                let idea = model.workspace.brainstorms.first(where: { $0.id == id })
            else { return }
            prepare(idea)
        }
    }

    private func selectInitialIdea() {
        if let focused = model.focusedBrainstormID {
            if drafts.brainstorm(id: focused) != nil { return }
            if let idea = model.workspace.brainstorms.first(where: { $0.id == focused }) {
                prepare(idea)
                return
            }
        }
        if let idea = ideas.first(where: { !$0.withdrawn }) ?? ideas.first {
            prepare(idea)
            model.focusedBrainstormID = idea.id
        } else if let draft = drafts.brainstorms(caseID: researchCase.id).first {
            model.focusedBrainstormID = draft.id
        } else {
            createIdea()
        }
    }

    private func createIdea() {
        let draft = drafts.brainstorm(
            existing: nil,
            caseID: researchCase.id,
            anchorAsset: model.selectedAsset
        )
        model.focusedBrainstormID = draft.id
    }

    private func prepare(_ idea: Brainstorm) {
        _ = drafts.brainstorm(
            existing: idea,
            caseID: researchCase.id,
            anchorAsset: nil
        )
    }
}

private struct ReaderBrainstormEditor: View {
    @EnvironmentObject private var model: WorkbenchModel
    let initialDraft: ReaderBrainstormDraft
    @ObservedObject var drafts: ReaderDrafts
    private var draft: ReaderBrainstormDraft { drafts.brainstorm(id: initialDraft.id) ?? initialDraft }

    private var title: Binding<String> {
        Binding(get: { draft.title }, set: { drafts.updateBrainstorm(id: initialDraft.id, title: $0) })
    }

    private var bodyText: Binding<String> {
        Binding(get: { draft.body }, set: { drafts.updateBrainstorm(id: initialDraft.id, body: $0) })
    }
    @State private var saveFailed = false

    private var current: Brainstorm? {
        model.workspace.brainstorms.first { $0.id == initialDraft.id }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TextField("随想标题", text: title)
                    .font(model.titleFont(21))
                    .textFieldStyle(.plain)
                TextField("把还未成形的判断、联想和问题先放在这里…", text: bodyText, axis: .vertical)
                    .font(model.bodyFont())
                    .lineLimit(14...)
                    .textFieldStyle(.plain)
                    .padding(14)
                    .background(model.palette.canvas)
                    .overlay { Rectangle().stroke(model.palette.line, lineWidth: 1) }
                if let current, current.title != draft.title || current.bodyMarkdown != draft.body {
                    Button("放弃草稿") { model.discardBrainstorm(id: draft.id) }
                        .help("保留上次已保存的随想")
                }
                if let current, !current.editHistory.isEmpty {
                    DisclosureGroup("编辑留痕 · \(current.editHistory.count)") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(current.editHistory.enumerated()), id: \.offset) { _, edit in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(edit.title).font(model.bodyFont(12))
                                    if !edit.bodyMarkdown.isEmpty {
                                        Text(edit.bodyMarkdown)
                                            .font(model.bodyFont(11))
                                            .foregroundStyle(model.palette.ink)
                                            .lineLimit(5)
                                    }
                                    Text(edit.updatedAt).font(model.monoFont(9)).foregroundStyle(model.palette.muted)
                                }
                            }
                        }
                        .padding(.top, 8)
                    }
                }
                if saveFailed {
                    Text("保存失败，草稿仍保留在当前会话。")
                        .font(model.bodyFont(11))
                        .foregroundStyle(.red)
                }
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                if let current {
                    Button(current.withdrawn ? "恢复随想" : "撤回随想", action: toggleWithdrawal)
                        .buttonStyle(.plain)
                        .foregroundStyle(model.palette.muted)
                } else {
                    Button("放弃草稿") { model.discardBrainstorm(id: initialDraft.id) }
                        .buttonStyle(.plain)
                        .foregroundStyle(model.palette.muted)
                }
                Spacer()
                Text("⌘S").font(model.monoFont(9)).foregroundStyle(model.palette.muted)
                Button("保存", action: save)
                    .keyboardShortcut("s", modifiers: .command)
                    .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
            }
            .padding(.horizontal, 16)
            .frame(height: 54)
            .background(model.palette.surface)
            .overlay(alignment: .top) { Rectangle().fill(model.palette.line).frame(height: 1) }
        }
    }

    private func save() {
        let caseIDs = current?.caseIds ?? [initialDraft.caseID]
        let assets = current?.assets ?? initialDraft.anchorAsset.map { [$0] } ?? []
        let value = Brainstorm(
            id: initialDraft.id,
            title: draft.title,
            bodyMarkdown: draft.body,
            caseIds: caseIDs,
            assets: assets,
            collectedItemIds: current?.collectedItemIds ?? [],
            editHistory: current?.editHistory ?? [],
            withdrawn: current?.withdrawn ?? false,
            updatedAt: WorkbenchTime.now()
        )
        saveFailed = !model.saveBrainstorm(value)
    }

    private func toggleWithdrawal() {
        guard var value = current else { return }
        value.withdrawn.toggle()
        value.updatedAt = WorkbenchTime.now()
        saveFailed = !model.saveBrainstorm(value)
    }
}
