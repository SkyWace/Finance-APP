import SwiftUI

enum Theme: String, CaseIterable {
    case system, dark, light

    var label: String {
        switch self {
        case .system: "Comme le système"
        case .dark: "Sombre « Nuit & Saphir »"
        case .light: "Clair « Lin & Prune »"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .dark: .dark
        case .light: .light
        }
    }
}

/// Memes couleurs que l'application desktop et le site : « Lin & Prune » en clair, « Nuit &
/// Saphir » en sombre. Une couleur n'est jamais seule a porter une information.
enum Palette {
    static let background = color(0xF6F3EE, 0x12161F)
    static let surface = color(0xFFFFFF, 0x1A2030)
    static let track = color(0xECE7DF, 0x2F374A)
    static let accent = color(0x6B3F7A, 0x6E9BFF)
    static let accentText = color(0x6B3F7A, 0x9DBBFF)
    static let onAccent = color(0xFFFFFF, 0x0E1219)
    static let muted = color(0x615A66, 0x8F99AD)
    static let positive = color(0x1E7A4C, 0x5DD39E)
    static let negative = color(0xB3261E, 0xFF8A80)
    static let warning = color(0x8A5A00, 0xF4B860)
    static let forecast = color(0xC46A4F, 0x9DBBFF)

    private static func color(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? dark : light) })
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}

/// Bouton principal, sur toute la largeur.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Palette.onAccent)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Palette.accent, in: .rect(cornerRadius: 14))
            .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.8 : 1)
    }
}
