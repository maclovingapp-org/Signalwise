import AppKit
import SwiftUI

/// The app's icons, by meaning. Each maps to one SF Symbol, so the same action always uses the same symbol in
/// the window, menus and onboarding.
enum Glyph: String, CaseIterable {
    case pause, play, scan, search, clear, export, details, advice, lock, unlock, warning, check, info
    case chevronDown, chevronUp, sortUp, sortDown, settings, wave, pin, location, hidden, graph, sidebar, channels, noise, speed

    var symbolName: String {
        switch self {
        case .pause: "pause.fill"
        case .play: "play.fill"
        case .scan: "arrow.clockwise"
        case .search: "magnifyingglass"
        case .clear: "xmark.circle.fill"
        case .export: "square.and.arrow.up"
        case .details: "info.circle"
        case .advice: "lightbulb"
        case .lock: "lock"
        case .unlock: "lock.open"
        case .warning: "exclamationmark.triangle.fill"
        case .check: "checkmark.circle.fill"
        case .info: "info.circle"
        case .chevronDown: "chevron.down"
        case .chevronUp: "chevron.up"
        case .sortUp: "chevron.up"
        case .sortDown: "chevron.down"
        case .settings: "gearshape"
        case .wave: "wifi"
        case .pin: "pin"
        case .location: "location"
        case .hidden: "eye.slash"
        case .graph: "chart.xyaxis.line"
        case .sidebar: "sidebar.trailing"
        case .channels: "chart.bar.xaxis"
        case .noise: "waveform"
        case .speed: "gauge.with.dots.needle.67percent"
        }
    }
}

/// Draws a glyph at a size, in the current foreground style.
struct GlyphView: View {
    let glyph: Glyph
    var size: CGFloat = 14

    var body: some View {
        Image(systemName: glyph.symbolName)
            .font(.system(size: size))
            .imageScale(.medium)
            .frame(width: size + 4, height: size + 4)
            .accessibilityHidden(true)
    }
}

extension Glyph {
    /// A template image for the menu bar (AppKit draws it in the menu bar's colour).
    @MainActor func templateImage(size: CGFloat = 15) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Signalwise")?
            .withSymbolConfiguration(configuration) ?? NSImage()
        image.isTemplate = true
        return image
    }
}
