import SwiftUI

struct PaperPalette {
    let dark: Bool
    private func rgb(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
              blue: Double(hex & 255) / 255, opacity: 1)
    }
    var canvas: Color { rgb(dark ? 0x101114 : 0xF5F3EE) }
    var surface: Color { rgb(dark ? 0x18191C : 0xFFFFFF) }
    var line: Color { dark ? Color.white.opacity(0.13) : rgb(0xD8D4CA) }
    var grid: Color { dark ? Color.white.opacity(0.035) : rgb(0x111318).opacity(0.045) }
    var royal: Color { rgb(dark ? 0x1E64E8 : 0x034694) }
    var accent: Color { rgb(dark ? 0x85B8FF : 0x1A5EDB) }
    var ink: Color { rgb(dark ? 0xF2F0EA : 0x16181F) }
    var black: Color { rgb(dark ? 0xF2F0EA : 0x111111) }
    var muted: Color { rgb(dark ? 0x9BA3B4 : 0x5B6170) }
    var stamp: Color { rgb(dark ? 0x182136 : 0xECF2FA) }
}

struct PaperGrid: View {
    let palette: PaperPalette
    var body: some View {
        Canvas { context, size in
            var lines = Path()
            for index in 1..<12 {
                let x = size.width * CGFloat(index) / 12
                lines.move(to: CGPoint(x: x, y: 0))
                lines.addLine(to: CGPoint(x: x, y: size.height))
            }
            context.stroke(lines, with: .color(palette.grid), lineWidth: 1)
        }
        .background(palette.canvas)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
