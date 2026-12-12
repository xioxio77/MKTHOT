import SwiftUI

struct EditorialField: ViewModifier {
    let palette: PaperPalette

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(palette.surface)
            .overlay { Rectangle().stroke(palette.line, lineWidth: 1) }
    }
}

extension View {
    func editorialField(palette: PaperPalette) -> some View {
        modifier(EditorialField(palette: palette))
    }
}
