import AppKit
import SignalwiseCore
import SwiftUI

// Signalwise's design tokens: a dark instrument dashboard (owner's references, 2026-12-19). Black window,
// graphite tiles with a hairline edge, the system font for words and its monospaced cut (slashed zeros) for
// readings, and a small set of bright colours that only ever mark live data or state. The app is always dark.
// docs/design-system.md documents every role.

// MARK: - Colour

/// A colour with a value for Increase Contrast.
struct Tone: Sendable {
    let hex: UInt32
    let highContrast: UInt32

    init(_ hex: UInt32, highContrast: UInt32? = nil) {
        self.hex = hex
        self.highContrast = highContrast ?? hex
    }

    var nsColor: NSColor {
        NSColor(name: nil) { appearance in
            let strong = appearance.bestMatch(from: [.darkAqua, .accessibilityHighContrastDarkAqua, .aqua, .accessibilityHighContrastAqua])
            return NSColor(hex: strong == .accessibilityHighContrastDarkAqua || strong == .accessibilityHighContrastAqua ? self.highContrast : self.hex)
        }
    }

    var color: Color { Color(nsColor: nsColor) }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

/// Colours by role.
enum Palette {
    enum Hex {
        static let panel: UInt32 = 0x1C1C1E
        static let ink = Tone(0xF5F5F7, highContrast: 0xFFFFFF)
        static let ink2 = Tone(0xA4A4AB, highContrast: 0xD6D6DB)
        static let ink3 = Tone(0x8A8A91, highContrast: 0xC2C2C8)
        static let mint = Tone(0x1CF29A)
        static let lime = Tone(0xC6FF1A)
        static let cyan = Tone(0x64D2FF)
        static let purple = Tone(0xC86BFA)
        static let orange = Tone(0xFF9F0A)
        static let yellow = Tone(0xFFD60A)
        static let red = Tone(0xFF5A50, highContrast: 0xFF8078)
    }

    // Surfaces.
    static let window = Color.black
    /// Tiles on the black window: a very slight light from above.
    static let panel = Color(nsColor: NSColor(hex: Hex.panel))
    static let panelTop = Color(nsColor: NSColor(hex: 0x232326))
    /// Cards, buttons and badges on a tile.
    static let raised = Color(nsColor: NSColor(hex: 0x2C2C2F))
    /// The selected segment of a control.
    static let lifted = Color(nsColor: NSColor(hex: 0x48484C))
    /// Wells: segmented tracks, the search field.
    static let inset = Color(nsColor: NSColor(hex: 0x0E0E10))
    /// Unlit segments and dots.
    static let unlit = Color(nsColor: NSColor(hex: 0x3A3A3D))
    static let hover = Color.white.opacity(0.07)
    static let selection = Color(nsColor: Hex.mint.nsColor).opacity(0.15)

    // Lines.
    static let rule = Tone(0x343437, highContrast: 0x77777D).color
    static let gridMinor = Color.white.opacity(0.055)
    static let gridMajor = Color.white.opacity(0.10)
    static let stroke = Color.white.opacity(0.28)

    // Text.
    static let ink = Hex.ink.color
    static let ink2 = Hex.ink2.color
    static let ink3 = Hex.ink3.color

    // State and live data.
    static let mint = Hex.mint.color
    static let lime = Hex.lime.color
    static let cyan = Hex.cyan.color
    static let purple = Hex.purple.color
    static let yellow = Hex.yellow.color
    static let accent = mint
    static let onAccent = Color.black
    static let good = mint
    static let warn = Hex.orange.color
    static let bad = Hex.red.color
    static let focus = cyan

    /// One colour per network, kept between chart, table and graph.
    static let networkTones: [Tone] = [
        Tone(0x64D2FF), Tone(0xFF9F0A), Tone(0xBF6BFA), Tone(0xC6FF1A), Tone(0xFF6FB5), Tone(0x4C8DFF),
        Tone(0xFFD60A), Tone(0x1CF29A), Tone(0xFF6B5E), Tone(0x8E8BFF), Tone(0x3ED8C6), Tone(0xD2B15C),
    ]
    static let networkColors: [Color] = networkTones.map(\.color)

    static func network(_ index: Int) -> Color { networkColors[((index % networkColors.count) + networkColors.count) % networkColors.count] }

    /// How busy a channel is. Always shown with a number or a name as well.
    static func load(_ level: ChannelLoad.Level) -> Color {
        switch level {
        case .clear: unlit
        case .light: mint
        case .busy: yellow
        case .crowded: bad
        }
    }
}

// MARK: - Type

/// The type scale: the system font for words, its monospaced cut (slashed zeros, every digit the same width) for
/// readings. 11 pt for captions and axis labels, 13 pt for almost everything, then 15, 22 and 30 pt readings.
enum TypeRole: CaseIterable {
    case hero           // the one big number on a tile
    case readout        // large readings
    case readoutSmall   // secondary readings
    case title          // tile and page titles
    case headline       // emphasised body, list titles
    case body
    case label          // control text
    case caption        // notes, "based on" lines, secondary text
    case overline       // small tracked capitals above a reading
    case table          // words in table cells
    case value          // numbers in tables and lists
    case tableHeader
    case axis           // chart axes and legends

    var size: CGFloat {
        switch self {
        case .hero: 30
        case .readout: 22
        case .readoutSmall, .title: 15
        case .headline, .body, .label, .table: 13
        case .value: 12
        case .caption, .tableHeader, .axis: 11
        case .overline: 10
        }
    }

    var weight: Font.Weight {
        switch self {
        case .title, .headline: .semibold
        case .hero, .readout, .readoutSmall, .label, .tableHeader, .overline, .value: .medium
        default: .regular
        }
    }

    var monospaced: Bool {
        switch self {
        case .hero, .readout, .readoutSmall, .value, .axis: true
        default: false
        }
    }
}

/// The person's text size, from Settings and the system's Dynamic Type.
struct TextScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    var textScale: CGFloat {
        get { self[TextScaleKey.self] }
        set { self[TextScaleKey.self] = newValue }
    }
}

enum TextSize: String, CaseIterable, Identifiable {
    case small, standard, large, larger
    var id: String { rawValue }
    var scale: CGFloat {
        switch self {
        case .small: 0.92
        case .standard: 1
        case .large: 1.15
        case .larger: 1.3
        }
    }
    var name: String {
        switch self {
        case .small: "Small"
        case .standard: "Standard"
        case .large: "Large"
        case .larger: "Larger"
        }
    }
}

@MainActor
enum FontCache {
    /// The system font for a role at the person's text size. `weight` overrides the role's weight.
    static func font(_ role: TypeRole, scale: CGFloat, weight: Font.Weight? = nil) -> Font {
        let size = (role.size * scale).rounded(.toNearestOrAwayFromZero)
        let font = Font.system(size: size, weight: weight ?? role.weight, design: role.monospaced ? .monospaced : .default)
        return role.monospaced ? font : font.monospacedDigit()
    }
}

struct RoleFont: ViewModifier {
    let role: TypeRole
    let weight: Font.Weight?
    @Environment(\.textScale) private var scale
    @Environment(\.dynamicTypeSize) private var dynamicType

    func body(content: Content) -> some View {
        content.font(FontCache.font(role, scale: scale * Metrics.dynamicTypeFactor(dynamicType), weight: weight))
    }
}

extension View {
    /// Sets a type role from the scale (`.type(.body)`), optionally at another weight.
    func type(_ role: TypeRole, weight: Font.Weight? = nil) -> some View {
        modifier(RoleFont(role: role, weight: weight))
    }
}

// MARK: - Spacing, radii, motion

enum Space {
    static let hair: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

enum Radius {
    /// Tiles on the window.
    static let tile: CGFloat = 20
    /// Cards inside a tile.
    static let card: CGFloat = 12
    /// Buttons and the search field.
    static let control: CGFloat = 11
    /// Segmented tracks; the selected segment is inset by 2 points, so its corners are 7.
    static let track: CGFloat = 9
    static let chip: CGFloat = 6
    /// Selected and hovered rows.
    static let row: CGFloat = 8
}

enum Metrics {
    /// Margin between the window edge and the tiles.
    static let windowMargin: CGFloat = 14
    /// The gap between tiles.
    static let tileGap: CGFloat = 10
    static let tilePadding: CGFloat = 14
    /// The strip at the top that holds the window buttons and moves the window.
    static let titleStrip: CGFloat = 30
    static let barControlHeight: CGFloat = 36
    static let barSpacing: CGFloat = 8
    static let sidePanelWidth: CGFloat = 320
    static let rowHeight: CGFloat = 28
    static let controlHeight: CGFloat = 24
    static let hairline: CGFloat = 1
    static let focusRing: CGFloat = 2
    static let minWindow = CGSize(width: 1080, height: 700)
    static let defaultWindow = CGSize(width: 1380, height: 860)

    static func dynamicTypeFactor(_ size: DynamicTypeSize) -> CGFloat {
        switch size {
        case .xSmall, .small: 0.94
        case .medium, .large: 1
        case .xLarge: 1.08
        case .xxLarge: 1.16
        case .xxxLarge: 1.24
        default: 1.32
        }
    }
}

enum Motion {
    /// Panel and selection changes.
    static let quick = Animation.easeOut(duration: 0.16)
    static let settle = Animation.easeInOut(duration: 0.24)

    static func quick(_ reduceMotion: Bool) -> Animation? { reduceMotion ? nil : quick }
    static func settle(_ reduceMotion: Bool) -> Animation? { reduceMotion ? nil : settle }
}
