import SwiftUI

struct InlineErrorBanner: View {
    @EnvironmentObject private var model: WorkbenchModel
    @Binding var message: String?

    var body: some View {
        if let message {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(model.palette.accent)
                Text(message)
                    .font(model.bodyFont(12))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Spacer(minLength: 8)
                Button("关闭", systemImage: "xmark") { self.message = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .accessibilityLabel("关闭错误提示")
            }
            .padding(10)
            .background(model.palette.stamp)
            .overlay(alignment: .bottom) { Divider().foregroundStyle(model.palette.line) }
        }
    }
}
