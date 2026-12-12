import MKTHOTCore
import SwiftUI

struct OriginalCaptureView: View {
    let capture: OriginalCapture

    var body: some View {
        OriginalImageViewer(
            title: capture.title ?? URL(fileURLWithPath: capture.path).lastPathComponent,
            source: .capture(capture),
            showsDismissButton: false
        )
        .id([capture.id, capture.path, capture.title ?? ""])
    }
}
