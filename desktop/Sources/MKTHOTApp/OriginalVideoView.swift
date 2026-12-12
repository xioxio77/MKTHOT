import MKTHOTCore
import SwiftUI

struct OriginalVideoView: View {
    @EnvironmentObject private var model: WorkbenchModel
    let video: ExternalVideoReference

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("PERSONAL / EXTERNAL VIDEO")
                    .font(model.monoFont(10))
                    .foregroundStyle(model.palette.accent)
                Text(video.title)
                    .font(model.titleFont(28).weight(.semibold))
                if let url = URL(string: video.url) {
                    Link(destination: url) {
                        Label("在原站打开视频", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(model.palette.royal)
                    Text(video.url)
                        .font(model.monoFont(10))
                        .foregroundStyle(model.palette.muted)
                        .textSelection(.enabled)
                }
                Divider()
                Text("时间戳")
                    .font(model.titleFont(18).weight(.semibold))
                if video.timepoints.isEmpty {
                    Text("暂无时间戳笔记").foregroundStyle(model.palette.muted)
                } else {
                    ForEach(Array(video.timepoints.enumerated()), id: \.offset) { _, point in
                        LabeledContent(Self.timecode(point.seconds)) {
                            Text(point.note).textSelection(.enabled)
                        }
                        .font(model.bodyFont(13))
                        .padding(.vertical, 6)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 780, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    static func timecode(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let displayLimit = 359_999_999.0
        if seconds > displayLimit { return "99999:59+" }
        let total = Int(seconds.rounded(.down))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
