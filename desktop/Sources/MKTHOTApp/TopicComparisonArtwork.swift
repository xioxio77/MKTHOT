import SwiftUI

struct TopicComparisonArtwork: View {
    @EnvironmentObject private var model: WorkbenchModel

    let choice: TopicVisualChoice
    @State private var zoomMode = ReaderZoomMode.fit

    var body: some View {
        VStack(spacing: 0) {
            let resolvedURL = choice.asset.flatMap(model.imageURL)
            if resolvedURL != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        zoomButtons
                        Spacer()
                        interactionHint
                    }
                    zoomButtons
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .frame(minHeight: 34)
                .background(model.palette.surface)
            }

            if let url = resolvedURL {
                ReaderImageCanvas(
                    imageURL: url,
                    zoomMode: zoomMode,
                    markers: [],
                    selectedMarkerID: nil,
                    onCanvasClick: { _ in },
                    onMarkerClick: { _ in }
                )
                .accessibilityLabel("\(choice.caseTitle) · \(choice.label)")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(choice.asset == nil ? "NO ARTWORK" : "LOCAL STUDY · PROVENANCE")
                        .font(model.monoFont(9).weight(.bold))
                        .foregroundStyle(model.palette.accent)
                    Text(choice.label)
                        .font(model.titleFont(14).weight(.semibold))
                        .foregroundStyle(model.palette.ink)
                    if !choice.observation.isEmpty {
                        Text(choice.observation)
                            .font(model.bodyFont(11))
                            .foregroundStyle(model.palette.muted)
                            .lineSpacing(3)
                            .lineLimit(5)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(model.palette.stamp)
            }
        }
        .background(model.palette.surface)
        .overlay { Rectangle().stroke(model.palette.line, lineWidth: 1) }
    }

    private var zoomButtons: some View {
        HStack(spacing: 5) {
            Button("适合窗口", action: fit)
                .buttonStyle(ReaderToolbarButtonStyle(
                    active: zoomMode.basis == .fit,
                    accent: model.palette.royal
                ))
                .accessibilityAddTraits(zoomMode.basis == .fit ? .isSelected : [])
            Button("100% 原像素", action: actualPixels)
                .buttonStyle(ReaderToolbarButtonStyle(
                    active: zoomMode.basis == .actualPixels,
                    accent: model.palette.royal
                ))
                .accessibilityAddTraits(zoomMode.basis == .actualPixels ? .isSelected : [])
        }
        .font(model.monoFont(9))
    }

    private var interactionHint: some View {
        Text("滚轮 / 捏合缩放 · 拖拽平移")
            .font(model.monoFont(9))
            .foregroundStyle(model.palette.muted)
    }

    private func fit() {
        zoomMode = .fit
    }

    private func actualPixels() {
        zoomMode = .actualPixels
    }
}
