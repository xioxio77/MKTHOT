import MKTHOTCore
import SwiftUI

struct ResearchArticleView: View {
    @EnvironmentObject private var model: WorkbenchModel
    let researchCase: ResearchCase
    var expandsToAvailableWidth = false
    @State private var tracking = false
    @State private var annotation: ParagraphAnnotation?
    private let space = "research-reading-position"

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    ForEach(Array(researchCase.sections.enumerated()), id: \.offset) { index, section in
                        sectionView(section, index: index)
                            .id("section-\(index)")
                            .background {
                                GeometryReader { proxy in
                                    Color.clear.preference(key: SectionPositions.self,
                                        value: [index: proxy.frame(in: .named(space)).minY])
                                }
                            }
                    }
                    channels
                    appendix
                }
                .frame(maxWidth: expandsToAvailableWidth ? .infinity : 700, alignment: .leading)
                .padding(22)
                .textSelection(.enabled)
            }
            .coordinateSpace(name: space)
            .onPreferenceChange(SectionPositions.self) { positions in
                guard tracking, !positions.isEmpty else { return }
                model.rememberSection(positions.filter { $0.value <= 30 }.keys.max(), in: researchCase)
            }
            .task(id: researchCase.id) {
                tracking = false
                if let target = focusedParagraphTarget() {
                    scroll.scrollTo(target, anchor: .center)
                } else if let session = model.workspace.lastSession, session.caseId == researchCase.id,
                   session.caseRevision == (try? researchCase.anchorRevision()), let section = session.sectionIndex,
                   researchCase.sections.indices.contains(section) {
                    scroll.scrollTo("section-\(section)", anchor: .top)
                }
                await Task.yield()
                tracking = true
            }
            .onChange(of: model.articleJumpRequest) { _ in
                guard let target = focusedParagraphTarget() else { return }
                withAnimation { scroll.scrollTo(target, anchor: .center) }
            }
        }
        .id(researchCase.id)
        .sheet(item: $annotation) { value in
            TextHighlightEditor(researchCase: researchCase, sectionIndex: value.sectionIndex,
                quote: value.quote, occurrence: value.occurrence, existing: nil)
                .environmentObject(model)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(researchCase.title).font(model.titleFont(28)).foregroundStyle(model.palette.black)
            if !researchCase.dek.isEmpty {
                MarkdownAnchoredLine(source: researchCase.dek, researchCase: researchCase)
                    .font(model.bodyFont()).foregroundStyle(model.palette.muted)
            }
            if !researchCase.question.isEmpty {
                MarkdownAnchoredLine(source: researchCase.question, researchCase: researchCase)
                    .font(model.titleFont(18)).foregroundStyle(model.palette.accent)
            }
        }
    }

    private func sectionView(_ section: ResearchSection, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(section.title).font(model.titleFont(20))
            ForEach(Array(section.paragraphs.enumerated()), id: \.offset) { paragraphIndex, paragraph in
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(ArticleMarkdownParser.blocks(from: paragraph).enumerated()), id: \.offset) { _, block in
                        MarkdownBlockView(block: block, researchCase: researchCase)
                    }
                    ParagraphAnnotationButton {
                        let quote = paragraph
                        let occurrence = ArticleMarkdownParser.occurrence(of: quote,
                            beforeParagraph: paragraphIndex, in: section.paragraphs)
                        annotation = ParagraphAnnotation(sectionIndex: index, quote: quote, occurrence: occurrence)
                    }
                }
                .id("paragraph-\(index)-\(paragraphIndex)")
                .padding(.vertical, 3)
                .background(highlighted(sectionIndex: index, paragraphIndex: paragraphIndex)
                    ? model.palette.stamp : Color.clear)
            }
            if !section.sourceIds.isEmpty { sourceButtons(section.sourceIds) }
        }
    }

    @ViewBuilder private var channels: some View {
        if !researchCase.channels.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("传播渠道").font(model.titleFont(19))
                ForEach(Array(researchCase.channels.enumerated()), id: \.offset) { _, channel in
                    Text(channel.channel).font(model.bodyFont(13).weight(.medium))
                    MarkdownBlockView(block: .paragraph(channel.finding), researchCase: researchCase)
                    if !channel.sourceIds.isEmpty { sourceButtons(channel.sourceIds) }
                }
            }
        }
    }

    private var appendix: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let boundary = researchCase.evidenceBoundary, !boundary.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("证据边界 / EVIDENCE").font(model.monoFont(9).weight(.medium))
                    MarkdownAnchoredLine(source: boundary, researchCase: researchCase).font(model.bodyFont(13))
                }
            }
            if !researchCase.openQuestions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("继续追问 / OPEN QUESTIONS").font(model.monoFont(9).weight(.medium))
                    ForEach(researchCase.openQuestions, id: \.self) { question in
                        HStack(alignment: .top) {
                            Text("—")
                            MarkdownAnchoredLine(source: question, researchCase: researchCase).font(model.bodyFont())
                        }
                    }
                }
            }
        }
        .foregroundStyle(model.palette.muted).padding(14)
        .frame(maxWidth: .infinity, alignment: .leading).background(model.palette.stamp.opacity(0.55))
    }

    private func sourceButtons(_ ids: [String]) -> some View {
        SourceFlowLayout(spacing: 5) {
            ForEach(Array(ids.enumerated()), id: \.element) { index, id in
                let title = researchCase.sources.first(where: { $0.id == id })?.title ?? id
                Button("[来源 \(index + 1)]") { model.openSource(id, in: researchCase) }
                    .buttonStyle(.plain).font(model.monoFont(9)).foregroundStyle(model.palette.accent)
                    .help("\(id) · \(title)")
                    .accessibilityLabel("来源 \(index + 1)，\(title)")
            }
        }
    }

    private func highlighted(sectionIndex: Int, paragraphIndex: Int) -> Bool {
        guard let id = model.focusedHighlightID,
              let mark = model.workspace.textHighlights.first(where: { $0.id == id }),
              mark.caseId == researchCase.id, mark.caseRevision == (try? researchCase.anchorRevision()),
              mark.sectionIndex == sectionIndex,
              researchCase.sections.indices.contains(sectionIndex) else { return false }
        return ArticleMarkdownParser.paragraphIndex(of: mark.quote, occurrence: mark.occurrence,
            in: researchCase.sections[sectionIndex].paragraphs) == paragraphIndex
    }

    private func focusedParagraphTarget() -> String? {
        guard let id = model.focusedHighlightID,
              let mark = model.workspace.textHighlights.first(where: { $0.id == id }),
              mark.caseId == researchCase.id, mark.caseRevision == (try? researchCase.anchorRevision()),
              researchCase.sections.indices.contains(mark.sectionIndex),
              let paragraph = ArticleMarkdownParser.paragraphIndex(of: mark.quote, occurrence: mark.occurrence,
                in: researchCase.sections[mark.sectionIndex].paragraphs) else { return nil }
        return "paragraph-\(mark.sectionIndex)-\(paragraph)"
    }
}

private struct ParagraphAnnotationButton: View {
    @EnvironmentObject private var model: WorkbenchModel
    @State private var hovering = false
    @FocusState private var focused: Bool
    let action: () -> Void

    var body: some View {
        Button("附正文批注 / 摘录引用", systemImage: "text.quote", action: action)
            .buttonStyle(.plain)
            .font(model.bodyFont(10))
            .foregroundStyle(hovering || focused ? model.palette.accent : model.palette.muted)
            .focused($focused)
            .onHover { hovering = $0 }
            .accessibilityHint("把整段正文作为引用，并附加个人批注")
    }
}

private struct SourceFlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        layout(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = layout(proposal: ProposedViewSize(width: bounds.width, height: bounds.height), subviews: subviews)
        for (index, point) in result.points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                proposal: .unspecified)
        }
    }

    private func layout(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, points: [CGPoint]) {
        let width = proposal.width ?? .greatestFiniteMagnitude
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        var points: [CGPoint] = []
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            usedWidth = max(usedWidth, x - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return (CGSize(width: min(width, max(0, usedWidth)), height: y + lineHeight), points)
    }
}

private struct ParagraphAnnotation: Identifiable {
    let id = UUID()
    let sectionIndex: Int
    let quote: String
    let occurrence: Int
}

private struct MarkdownBlockView: View {
    @EnvironmentObject private var model: WorkbenchModel
    let block: ArticleMarkdownBlock
    let researchCase: ResearchCase

    var body: some View {
        switch block {
        case .paragraph(let value):
            MarkdownAnchoredLine(source: value, researchCase: researchCase)
                .font(model.bodyFont()).foregroundStyle(model.palette.ink).lineSpacing(6)
        case .unorderedList(let items):
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 8) {
                        Text("•").foregroundStyle(model.palette.accent)
                        MarkdownAnchoredLine(source: item, researchCase: researchCase)
                            .font(model.bodyFont()).foregroundStyle(model.palette.ink)
                    }
                }
            }.padding(.leading, 4)
        case .table(let headers, let rows):
            let widths = headers.indices.map { column in
                let longest = ([headers] + rows).map { $0[column].count }.max() ?? 0
                let em = CGFloat(11 + model.typeStep)
                return min(column == 0 ? 10 * em : 15 * em, max(6 * em, CGFloat(longest) * em + 16))
            }
            ViewThatFits(in: .horizontal) {
                table(headers, rows: rows, widths: widths)
                VStack(alignment: .leading, spacing: 4) {
                    Label("左右滚动查看各列", systemImage: "arrow.left.and.right")
                        .font(model.monoFont(9)).foregroundStyle(model.palette.muted)
                    ScrollView(.horizontal) { table(headers, rows: rows, widths: widths) }
                        .scrollIndicators(.visible)
                }
            }
        }
    }

    private func table(_ headers: [String], rows: [[String]], widths: [CGFloat]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            tableRow(headers, widths: widths, header: true)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in tableRow(row, widths: widths, header: false) }
        }
        .fixedSize(horizontal: true, vertical: false)
        .overlay { Rectangle().strokeBorder(model.palette.line).allowsHitTesting(false) }
    }

    private func tableRow(_ cells: [String], widths: [CGFloat], header: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                MarkdownAnchoredLine(source: cell, researchCase: researchCase)
                    .foregroundStyle(model.palette.ink)
                    .font(header ? model.bodyFont(11).weight(.semibold) : model.bodyFont(11))
                    .padding(.horizontal, 7)
                    .frame(width: widths[index], alignment: .leading)
            }
        }
        .padding(.vertical, 6)
        .background(header ? model.palette.stamp : model.palette.surface)
        .overlay(alignment: .bottom) { Divider().allowsHitTesting(false) }
    }
}

private struct MarkdownAnchoredLine: View {
    @EnvironmentObject private var model: WorkbenchModel
    let source: String
    let researchCase: ResearchCase
    var body: some View {
        Text(ArticleMarkdownParser.attributed(from: source, figureCount: researchCase.visualReferences.count))
            .tint(model.palette.accent)
            .environment(\.openURL, OpenURLAction { url in
                switch model.articleURLRoute(url, in: researchCase) {
                case .figure: .handled
                case .web: .systemAction
                case .blocked: .discarded
                }
            })
    }
}

private struct SectionPositions: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
