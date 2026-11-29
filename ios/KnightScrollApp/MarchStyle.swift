import SwiftUI
import UIKit

enum MarchStyle {
    static let fontName = "BrokenConsole-Bold"

    static func font(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(fontName, size: size, relativeTo: style)
    }

    static func uiFont(_ size: CGFloat) -> UIFont {
        // UIAppFonts registers the supplied face before the app creates its first scene.
        UIFont(name: fontName, size: size) ?? UIFont.monospacedSystemFont(ofSize: size, weight: .bold)
    }

    static let void = rgb(8, 6, 10)
    static let iron = rgb(24, 22, 30)
    static let stone = rgb(38, 34, 44)
    static let parchment = rgb(240, 222, 184)
    static let dim = rgb(190, 170, 130)
    static let quiet = rgb(130, 115, 88)
    static let gilt = rgb(220, 174, 88)
    static let bright = rgb(255, 220, 130)
    static let deep = rgb(130, 96, 40)
    static let rune = rgb(200, 60, 50)
    static let goodHealth = rgb(130, 195, 135)
    static let midHealth = rgb(220, 180, 90)
    static let lowHealth = rgb(200, 70, 70)
    static let emptyHealth = rgb(40, 12, 12)

    static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: 1)
    }
}

/// The corners, red rivets and inset rim are the original Pygame artwork.
/// Stretching only the undecorated edges keeps them sharp on any size panel.
struct MarchPanel: View {
    var body: some View {
        Image("IronPanel")
            .resizable(capInsets: EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18))
            .interpolation(.none)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}
