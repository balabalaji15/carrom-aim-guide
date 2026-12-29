import SwiftUI
import UIKit
import CarromEngine

/// Central design tokens for the app's dark, lime-accented visual language.
enum Theme {
    // MARK: Surfaces
    static let background = Color(hex: 0x0A0C0B)
    static let backgroundSoft = Color(hex: 0x101312)
    static let surface = Color(hex: 0x151917)
    static let surfaceHigh = Color(hex: 0x1D2320)
    static let surfaceHigher = Color(hex: 0x252C28)
    static let stroke = Color.white.opacity(0.08)
    static let strokeStrong = Color.white.opacity(0.16)

    // MARK: Text
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.64)
    static let textTertiary = Color.white.opacity(0.40)

    // MARK: Brand
    static let lime = Color(hex: 0xC6FF3D)
    static let limeDeep = Color(hex: 0x8FD41A)
    static let amber = Color(hex: 0xFFC857)
    static let cyan = Color(hex: 0x5CE1E6)
    static let blue = Color(hex: 0x7FB8FF)
    static let coral = Color(hex: 0xFF7A6B)
    static let danger = Color(hex: 0xFF5D6C)
    static let mint = Color(hex: 0x7CFFB2)
    static let ink = Color(hex: 0x0A0C0B)

    // MARK: Metrics
    static let cardRadius: CGFloat = 24
    static let controlRadius: CGFloat = 16
    static let pagePadding: CGFloat = 20

    // MARK: Type scale (rounded system font)
    static func display(_ size: CGFloat = 32) -> Font { .system(size: size, weight: .heavy, design: .rounded) }
    static func title(_ size: CGFloat = 24) -> Font { .system(size: size, weight: .bold, design: .rounded) }
    static func headline(_ size: CGFloat = 17) -> Font { .system(size: size, weight: .semibold, design: .rounded) }
    static func body(_ size: CGFloat = 15) -> Font { .system(size: size, weight: .regular, design: .rounded) }
    static func caption(_ size: CGFloat = 12) -> Font { .system(size: size, weight: .semibold, design: .rounded) }
    static func mono(_ size: CGFloat = 13) -> Font { .system(size: size, weight: .medium, design: .monospaced) }
}

// MARK: - Color helpers

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }

    /// Builds a colour from `#RRGGBB` / `RRGGBB`. Returns `nil` for malformed strings.
    init?(hexString: String) {
        guard let normalized = AimSettings.normalizedHex(hexString) else { return nil }
        let digits = normalized.dropFirst()
        guard let value = UInt32(digits, radix: 16) else { return nil }
        self.init(hex: value)
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let red = CGFloat((hex >> 16) & 0xFF) / 255.0
        let green = CGFloat((hex >> 8) & 0xFF) / 255.0
        let blue = CGFloat(hex & 0xFF) / 255.0
        self.init(red: red, green: green, blue: blue, alpha: alpha)
    }

    convenience init?(hexString: String, alpha: CGFloat = 1.0) {
        guard let normalized = AimSettings.normalizedHex(hexString),
              let value = UInt32(normalized.dropFirst(), radix: 16) else { return nil }
        self.init(hex: value, alpha: alpha)
    }
}

// MARK: - Reusable view modifiers

struct CardModifier: ViewModifier {
    var padding: CGFloat = 18
    var radius: CGFloat = Theme.cardRadius
    var fill: Color = Theme.surface

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Theme.stroke, lineWidth: 1)
            )
    }
}

extension View {
    func card(padding: CGFloat = 18, radius: CGFloat = Theme.cardRadius, fill: Color = Theme.surface) -> some View {
        modifier(CardModifier(padding: padding, radius: radius, fill: fill))
    }

    /// Full-screen app background with soft brand glows.
    func appBackground() -> some View {
        background(AppBackground().ignoresSafeArea())
    }
}

/// A premium dark backdrop: deep charcoal with a faint lime aurora and a subtle teal counter-glow.
struct AppBackground: View {
    var body: some View {
        ZStack {
            Theme.background
            RadialGradient(
                colors: [Theme.lime.opacity(0.14), Theme.lime.opacity(0.0)],
                center: .init(x: 0.9, y: 0.02),
                startRadius: 8,
                endRadius: 420
            )
            RadialGradient(
                colors: [Theme.cyan.opacity(0.08), Theme.cyan.opacity(0.0)],
                center: .init(x: 0.05, y: 0.72),
                startRadius: 10,
                endRadius: 360
            )
            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.35)],
                startPoint: .center,
                endPoint: .bottom
            )
        }
    }
}

/// A simple haptic helper so interaction code stays readable. Respects the "Haptic feedback"
/// preference saved by `SettingsStore` under the same UserDefaults key.
enum Haptics {
    /// Mirrors `SettingsStore.Keys.haptics`; defaults to on when nothing is stored.
    private static let defaultsKey = "carrom.haptics.enabled.v1"

    private static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true
    }

    static func tap() {
        guard isEnabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func select() {
        guard isEnabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func success() {
        guard isEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        guard isEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}
