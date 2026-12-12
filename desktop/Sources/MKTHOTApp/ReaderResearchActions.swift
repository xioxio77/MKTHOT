import SwiftUI

struct ReaderCaseActions: View {
    let caseID: String
    @State private var showAgentWorkflow = false

    var body: some View {
        HStack(spacing: 12) {
            ReaderTopicButton(caseID: caseID)
            Button("Agent 续聊", systemImage: "text.bubble") { showAgentWorkflow = true }
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $showAgentWorkflow) { AgentWorkflowView(scope: .caseStudy(caseID)) }
    }
}

struct ReaderAnnotationActions: View {
    let caseID: String
    let title: String
    let bodyMarkdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ReaderTopicButton(caseID: caseID, note: title + "\n\n" + bodyMarkdown)
            CandidateDraftButton(title: title, bodyMarkdown: bodyMarkdown, caseIDs: [caseID])
        }
        .buttonStyle(.borderless)
    }
}

private struct ReaderTopicButton: View {
    let caseID: String
    var note: String?
    @State private var showMembership = false

    var body: some View {
        Button("发起或加入专题", systemImage: "rectangle.stack.badge.plus") { showMembership = true }
            .sheet(isPresented: $showMembership) { TopicMembershipSheet(caseID: caseID, note: note) }
    }
}
