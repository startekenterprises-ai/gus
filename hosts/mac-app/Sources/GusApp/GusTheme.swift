import AppKit
import SwiftUI

/// The Mac app's visual language (v0.90.1): warm paper,
/// deep navy, and the icon's gold — the Didone G's own
/// palette, carried through the window instead of the
/// flat system gray the app wore through v0.90.0. The
/// direction came from a side-by-side the operator
/// called: a warm, rounded, spacious chat surface
/// beside GUS's dense gray one, same bones, very
/// different feel.
///
/// Every color here is adaptive: the paper and surface
/// tones resolve per appearance through NSColor's
/// dynamic provider, so dark mode gets warm charcoal
/// instead of inverted cream, and no surface hardcodes
/// a light-only fill. Navy and gold are the brand pair
/// in both modes (gold deepens a touch in the dark so
/// it stays gold, not glare). Radii live here too, so
/// bubbles, cards, and the composer round to the same
/// hand.
enum GusTheme {
    /// The window's warm paper ground.
    static let paper = adaptive(light: 0xFAF6EF, dark: 0x1D1A16)
    /// Cards and bubbles sitting on the paper.
    static let surface = adaptive(light: 0xFFFFFF, dark: 0x2B2721)
    /// A quieter fill for strips and wells.
    static let surfaceMuted = adaptive(light: 0xF1E9DA, dark: 0x26221C)
    /// The brand navy — the operator's own bubbles,
    /// primary actions, selected text.
    static let navy = adaptive(light: 0x14264A, dark: 0x35507F)
    /// The icon's gold — selected rings and pills,
    /// small accents. Never body text.
    static let gold = adaptive(light: 0xB8912A, dark: 0xD4AF37)
    /// Hairlines on paper: warm, barely there.
    static var hairline: Color { Color.primary.opacity(0.09) }

    /// Corner radii, one hand: bubbles roundest,
    /// cards a step tighter, chips fully round by
    /// shape (Capsule) rather than number.
    static let bubbleRadius: CGFloat = 18
    static let cardRadius: CGFloat = 16
    static let composerRadius: CGFloat = 24

    /// One color, two appearances: the dynamic provider
    /// resolves against the window's actual appearance
    /// at draw time, so a mid-session light/dark flip
    /// repaints without a relaunch.
    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(
                from: [.aqua, .darkAqua]) == .darkAqua
            let value = isDark ? dark : light
            return NSColor(
                red: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1)
        })
    }
}
