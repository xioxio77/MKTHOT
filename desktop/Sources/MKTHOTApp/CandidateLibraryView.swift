import MKTHOTCore
import SwiftUI

struct CandidateLibraryView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: WorkbenchModel
    @State private var selectedForExport = Set<String>()
    @State private var editingCandidate: ObsidianCandidate?
    @State private var isCreatingCandidate = false
    @State private var pendingDeletion: ObsidianCandidate?
    @State private var exportDocument: MarkdownFileDocument?
    @State private var isExporting = false
    @State private var inlineError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Obsidian 沉淀候选")
                        .font(model.titleFont(22).weight(.semibold))
                    Text("候选保存在私人工作区。导出时由你选择文件位置。")
                        .font(model.bodyFont(11))
                        .foregroundStyle(model.palette.muted)
                }
                Spacer()
                Button("新建候选", systemImage: "plus", action: createCandidate)
                    .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
                Button("关闭", action: dismiss.callAsFunction)
                    .buttonStyle(ReaderToolbarButtonStyle(active: false, accent: model.palette.royal))
            }
            .padding(16)
            .background(model.palette.surface)
            .overlay(alignment: .bottom) { Divider().foregroundStyle(model.palette.line) }

            ScrollView {
                LazyVStack(spacing: 10) {
                    if model.workspace.obsidianCandidates.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "archivebox")
                                .font(.system(size: 26))
                            Text("还没有沉淀候选")
                                .font(model.titleFont(18).weight(.semibold))
                            Text("可从专题判断或已采纳的 Agent 结论创建，也可在这里新建。")
                                .font(model.bodyFont(12))
                                .foregroundStyle(model.palette.muted)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                    } else {
                        ForEach(model.workspace.obsidianCandidates) { candidate in
                            CandidateRowView(
                                candidate: candidate,
                                isSelectedForExport: selectedForExport.contains(candidate.id),
                                toggleExport: { toggleExport(candidate.id) },
                                edit: { edit(candidate) },
                                requestDeletion: { pendingDeletion = candidate }
                            )
                            .environmentObject(model)
                        }
                    }
                }
                .padding(16)
            }
        }
        .frame(minWidth: 450, idealWidth: 560, minHeight: 320, idealHeight: 450)
        .background { PaperGrid(palette: model.palette) }
        .safeAreaInset(edge: .top, spacing: 0) {
            InlineErrorBanner(message: $inlineError).environmentObject(model)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Text(selectedForExport.isEmpty ? "默认不导出任何候选" : "已选 \(selectedForExport.count) 条")
                    .font(model.monoFont(10))
                    .foregroundStyle(model.palette.muted)
                Spacer()
                Button("导出为 Markdown 文件", systemImage: "square.and.arrow.up", action: prepareExport)
                    .buttonStyle(ReaderPrimaryButtonStyle(color: model.palette.royal))
                    .disabled(selectedForExport.isEmpty)
            }
            .padding(12)
            .background(model.palette.surface)
            .overlay(alignment: .top) { Divider().foregroundStyle(model.palette.line) }
        }
        .sheet(item: $editingCandidate) { candidate in
            CandidateEditorView(candidate: candidate)
                .environmentObject(model)
        }
        .sheet(isPresented: $isCreatingCandidate) {
            CandidateEditorView(candidate: nil)
                .environmentObject(model)
        }
        .confirmationDialog(
            "删除这条沉淀候选？",
            isPresented: deletionConfirmation,
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { candidate in
            Button("删除“\(candidate.title)”", role: .destructive) { delete(candidate) }
            Button("取消", role: .cancel) { pendingDeletion = nil }
        } message: { _ in
            Text("删除只影响私人工作区中的这条候选。")
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .mkthotMarkdown,
            defaultFilename: "MKTHOT-沉淀候选.md",
            onCompletion: handleExport
        )
    }

    private var deletionConfirmation: Binding<Bool> {
        Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        )
    }

    private func createCandidate() {
        isCreatingCandidate = true
    }

    private func edit(_ candidate: ObsidianCandidate) {
        editingCandidate = candidate
    }

    private func toggleExport(_ id: String) {
        if selectedForExport.contains(id) {
            selectedForExport.remove(id)
        } else {
            selectedForExport.insert(id)
        }
    }

    private func delete(_ candidate: ObsidianCandidate) {
        if model.deleteObsidianCandidate(id: candidate.id) {
            selectedForExport.remove(candidate.id)
            pendingDeletion = nil
        } else {
            captureModelError("沉淀候选未能删除。")
        }
    }

    private func prepareExport() {
        let orderedIDs = model.workspace.obsidianCandidates.map(\.id).filter(selectedForExport.contains)
        let result = ObsidianDraftExporter.export(workspace: model.workspace, candidateIds: orderedIDs)
        guard result.unresolvedSelections.isEmpty else {
            inlineError = "沉淀候选导出未完成，请刷新候选列表后重试。"
            return
        }
        exportDocument = MarkdownFileDocument(markdown: result.markdown)
        isExporting = true
    }

    private func handleExport(_ result: Result<URL, Error>) {
        if case .failure(let error) = result, (error as NSError).code != NSUserCancelledError {
            inlineError = "Markdown 文件未能保存。\n\(error.localizedDescription)"
        }
    }

    private func captureModelError(_ fallback: String) {
        inlineError = model.errorMessage ?? fallback
        model.errorMessage = nil
    }
}
