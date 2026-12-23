import MaclovingOnboarding
import SignalwiseCore
import SwiftUI

/// First-run onboarding, built with the shared MaclovingOnboarding template in Signalwise's own dark look
/// (black window, graphite cards, mint actions). Three pages: what it does, the one permission,
/// how to start.
@MainActor
enum Onboarding {
    static var style: OnboardingStyle {
        var style = OnboardingStyle()
        style.titleFont = .system(size: 26, weight: .semibold)
        style.messageFont = .system(size: 15)
        style.primaryText = Palette.ink
        style.secondaryText = Palette.ink2
        style.accent = Palette.mint
        style.groupBackground = Palette.panel
        style.separator = Palette.rule
        style.cornerRadius = 16
        style.background = AnyView(WindowSurface())
        style.primaryButton = OnboardingButtonStyle(PillButtonStyle(tint: Palette.mint))
        style.secondaryButton = OnboardingButtonStyle(PillButtonStyle())
        style.colorScheme = .dark
        return style
    }

    @OnboardingBuilder
    static func pages(model: AppModel) -> [OnboardingPage] {
        OnboardingPage.welcome(
            title: "Welcome to Signalwise",
            message: "See every Wi-Fi network around this Mac, which channels overlap, and what to change to make yours better."
        ) {
            OnboardingChart()
        }
        OnboardingPage.custom(
            id: "location",
            title: "Show network names",
            message: "macOS shows Wi-Fi names and access point details only to apps with Location access. Signalwise never reads, stores or sends your location."
        ) {
            LocationStep(location: model.location)
        }
        OnboardingPage.done(
            title: "Ready when you are",
            message: "Signalwise scans while its window is open, every \(model.scanInterval) seconds. Each scan pauses Wi-Fi traffic for a moment.",
            finishTitle: "Start Scanning"
        ) {
            ShortcutList()
        }
    }
}

/// A small, live piece of the real channel chart, drawn with the bundled sample networks.
struct OnboardingChart: View {
    var body: some View {
        ChannelChart(band: .ghz2_4, networks: Self.sample, selection: [], hoveredID: nil, compact: true)
            .frame(width: 420, height: 124)
            .padding(.bottom, 8)
            .tileSurface(radius: 16)
            .accessibilityLabel("A channel chart: networks drawn as shapes across the channels they use")
    }

    static let sample: [NetworkRecord] = {
        var tracker = NetworkTracker()
        let date = Date(timeIntervalSince1970: 0)
        let observations = [(1, -62, ChannelWidth.mhz20), (3, -78, .mhz20), (6, -48, .mhz40), (6, -71, .mhz20), (9, -83, .mhz20), (11, -58, .mhz20), (11, -80, .mhz20)]
            .enumerated().map { index, item in
                Sighting(ssid: "Sample \(index)", bssid: String(format: "02:00:00:00:00:%02x", index + 3), rssi: item.1, noise: -92,
                            band: .ghz2_4, channel: item.0, width: item.2)
            }
        tracker.ingest(ScanFrame(connection: nil, observations: observations, namesRevealed: true), at: date, registry: OUIRegistry(lines: ""))
        return tracker.networks
    }()
}

/// The Location step: why, the live status, and the button that asks macOS (or opens System Settings).
struct LocationStep: View {
    let location: LocationAccess

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                GlyphView(glyph: .location, size: 18).foregroundStyle(location.isAllowed ? Palette.good : Palette.warn)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Location").type(.headline).foregroundStyle(Palette.ink)
                    Text(location.status.name).type(.caption).foregroundStyle(location.isAllowed ? Palette.good : Palette.ink2)
                }
                Spacer()
                if location.isAllowed {
                    GlyphView(glyph: .check, size: 16).foregroundStyle(Palette.good)
                } else {
                    Button(location.status == .notDetermined ? "Allow Location" : "Open System Settings") { location.requestOrOpenSettings() }
                        .buttonStyle(PillButtonStyle(tint: Palette.mint, compact: true))
                        .disabled(location.status == .restricted)
                }
            }
            .padding(Space.m)
            .tileSurface(radius: 16)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Location: \(location.status.name)")
            Text("Without it you still see every network's channel, width and signal, with the names hidden.")
                .type(.caption).foregroundStyle(Palette.ink3).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 440)
    }
}

/// The keys worth knowing, as key caps.
struct ShortcutList: View {
    private let items: [(keys: [String], title: String)] = [
        (["⌘", "R"], "Scan now"),
        (["⇧", "⌘", "P"], "Pause or resume scanning"),
        (["Space"], "Keep the selected networks in the graph"),
        (["⌥", "⌘", "I"], "Details of the selected network"),
        (["⌘", "E"], "Export the table as CSV"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(items, id: \.title) { item in
                HStack(spacing: Space.m) {
                    HStack(spacing: 3) {
                        ForEach(item.keys, id: \.self) { key in
                            Text(key).type(.label).foregroundStyle(Palette.ink)
                                .padding(.horizontal, 6).frame(minWidth: 22, minHeight: 22)
                                .background(Palette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                    .frame(width: 110, alignment: .leading)
                    Text(item.title).type(.body).foregroundStyle(Palette.ink2)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: 440, alignment: .leading)
    }
}
