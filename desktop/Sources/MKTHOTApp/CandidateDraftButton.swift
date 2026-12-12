import MKTHOTCore
import SwiftUI

struct CandidateDraftButton: View {
    @EnvironmentObject private var model: WorkbenchModel
    @State private var isPresentingEditor = false

    let title: String
    let bodyMarkdown: String
    let caseIDs: [String]

    var body: some View {
        Button("标为 Obsidian 沉淀候选", systemImage: "archivebox", action: presentEditor)
            .sheet(isPresented: $isPresentingEditor) {
                CandidateEditorView(
                    candidate: nil,
                    suggestedTitle: title,
                    suggestedBodyMarkdown: bodyMarkdown,
                    suggestedCaseIDs: validCaseIDs
                )
                .environmentObject(model)
            }
    }

    private var validCaseIDs: [String] {
        let known = Set(model.cases.map(\.id) + model.workspace.snapshots.map(\.record.id))
        return caseIDs.reduce(into: []) { result, id in
            if known.contains(id), !result.contains(id) { result.append(id) }
        }
    }

    private func presentEditor() {
        isPresentingEditor = true
    }
}
