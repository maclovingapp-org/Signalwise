import AppKit
import MaclovingAbout
import MaclovingKit
import MaclovingOnboarding
import SignalwiseCore
import SwiftUI

/// Debug-only tools: the fixture mode (replays a recorded scan for tests and screenshots), saving a live
/// scan as a fixture, and the screenshot renderer. Release builds contain none of it: the fixtures are not
/// copied into Release bundles and every entry point here is compiled out.
@MainActor
enum DebugSupport {
    /// `-fixture <name>` replays `Fixtures/<name>.json` instead of scanning.
    static func launchSource() -> (any ScanSource)? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-fixture"), index + 1 < arguments.count else { return nil }
        return fixtureSource(named: arguments[index + 1])
        #else
        return nil
        #endif
    }

    static var fixtureNames: [String] {
        #if DEBUG
        guard let directory = Bundle.main.resourceURL?.appendingPathComponent("Fixtures"),
              let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return [] }
        return files.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.sorted()
        #else
        return []
        #endif
    }

    /// Hosting unit tests: no window, so no scans of the real Wi-Fi and no onboarding.
    static let isHostingTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// Screenshot runs don't open the main window (they render it offscreen instead).
    static var suppressesMainWindow: Bool {
        #if DEBUG
        isHostingTests || ProcessInfo.processInfo.arguments.contains("-snapshots")
        #else
        false
        #endif
    }

    /// Screenshot runs don't show onboarding on launch.
    static var suppressesOnboarding: Bool {
        #if DEBUG
        isHostingTests || ProcessInfo.processInfo.arguments.contains("-snapshots") || ProcessInfo.processInfo.arguments.contains("-skipOnboarding")
        #else
        false
        #endif
    }

    static func fixtureSource(named name: String) -> FixtureSource? {
        #if DEBUG
        guard let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"),
              let data = try? Data(contentsOf: url),
              let file = try? FixtureFile.load(data) else { return nil }
        return FixtureSource(file: file)
        #else
        return nil
        #endif
    }

    /// `-snapshots <dir>` renders the review screenshots once the fixture has scanned, then quits.
    static func runLaunchTasks(model: AppModel, macloving: Macloving) {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-snapshots"), index + 1 < arguments.count else { return }
        // Sandboxed: write inside the app's container, then copy the files out.
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).appendingPathComponent(arguments[index + 1], isDirectory: true)
        let includeOnboarding = arguments.contains("-withOnboarding")
        // Background-only: no Dock icon, never activates, so a snapshot run can't take focus.
        NSApp?.setActivationPolicy(.prohibited)
        Task {
            // Publish the fixture's frames directly at their recorded spacing (two passes, so the signal graph
            // shows a few minutes of history), ending now. The window may be behind other apps (`open -g`).
            model.freezeForSnapshots()
            if let fixture = model.source as? FixtureSource {
                let frames = fixture.file.frames
                let span = (frames.last?.offset ?? 0) + 10
                let end = Date()
                for pass in 0..<2 {
                    for frame in frames {
                        let offset = Double(pass) * span + frame.offset - (2 * span - 10)
                        await model.publish(frame, at: end.addingTimeInterval(offset))
                    }
                }
            }
            await Snapshots(model: model, macloving: macloving, directory: directory, includeOnboarding: includeOnboarding).run()
            NSApp.terminate(nil)
        }
        #endif
    }

    struct Menu: View {
        let model: AppModel

        var body: some View {
            #if DEBUG
            Divider()
            SwiftUI.Menu("Debug: Scan Source") {
                Button("Live Wi-Fi") { model.useLiveScanning() }
                Divider()
                ForEach(DebugSupport.fixtureNames, id: \.self) { name in
                    Button("Replay \(name)") {
                        if let source = DebugSupport.fixtureSource(named: name) { model.use(source: source) }
                    }
                }
                Divider()
                Button("Save Last Scan as Fixture…") { DebugSupport.saveLastScan(model: model) }
                    .disabled(model.lastFrame == nil || model.isUsingFixture)
            }
            #endif
        }
    }

    /// Writes the last live scan as a fixture file the person chooses (for capturing real environments).
    static func saveLastScan(model: AppModel) {
        guard let frame = model.lastFrame else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "recorded-scan.json"
        panel.message = "Saves the last scan (names, addresses and beacons) as a recording for tests."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let file = FixtureFile(name: "Recorded scan", summary: "A real scan with \(frame.observations.count) networks.",
                               source: "Recorded on a Mac with CoreWLAN.", recordedAt: model.lastScan ?? Date(), frames: [frame])
        try? file.encoded().write(to: url, options: .atomic)
    }
}

#if DEBUG
/// Renders the design-review screenshots from the running app: the main window at its smallest and a normal
/// size, with the advice, channels and details tabs; Settings; the menu bar panel; every onboarding page.
/// Everything is drawn offscreen: windows are never ordered in, the app never activates (a snapshot run is a
/// prohibited, background-only app with its main window suppressed) and no input is posted, so the person keeps
/// working undisturbed.
@MainActor
struct Snapshots {
    let model: AppModel
    let macloving: Macloving
    let directory: URL
    /// Onboarding pages are rendered too (offscreen, like everything else).
    let includeOnboarding: Bool

    func run() async {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The real main window view, hosted in a window like the app's (hidden title bar, full-size content),
        // drawn offscreen as if it were the key window, never ordered in, so nothing appears and no app loses focus.
        let host = NSHostingView(rootView: MainWindow(model: model, macloving: macloving).environment(\.textScale, model.textSize.scale))
        let window = OffscreenWindow(contentRect: CGRect(origin: .zero, size: Metrics.defaultWindow),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // Only the minimum size constrains the window; otherwise the hosting view resizes it on first layout.
        host.sizingOptions = [.minSize]
        window.contentView = host
        model.windowVisible = false
        let current = model.currentNetwork
        let other = model.allNetworks.first { !$0.isCurrent && $0.beacon != nil && $0.band == .ghz5 && $0.rssi > -75 }

        let sizes: [(String, CGSize)] = [("normal", CGSize(width: 1440, height: 900)), ("smallest", Metrics.minWindow)]
        for (sizeName, size) in sizes {
            // The app is always dark, so one appearance is enough here.
            do {
                window.appearance = NSAppearance(named: .darkAqua)
                window.setContentSize(size)
                model.selection = []
                model.chartBand = model.connection?.band ?? .ghz2_4
                model.sideTab = .advice
                await capture(window, size: size, "main-advice-\(sizeName)")
                for band in Band.allCases {
                    model.chartBand = band
                    model.sideTab = .channels
                    await capture(window, size: size, "main-channels-\(band.rawValue)-\(sizeName)")
                }
                if let current, let other {
                    model.selection = [other.id]
                    model.anchorID = other.id
                    model.setPinned([current.id, other.id], actionName: "")
                    model.sideTab = .details
                    model.chartBand = other.band
                    await capture(window, size: size, "main-details-\(sizeName)")
                    model.setPinned([], actionName: "")
                    model.selection = []
                }
            }
        }
        for category in SettingsCategory.allCases {
            await render(SettingsView(model: model, category: category), name: "settings-\(category.rawValue)", appearance: .aqua)
        }
        await render(MenuBarReadout(model: model), name: "menubar", appearance: .aqua)
        let graphed = model.allNetworks.prefix(5).map { (network: $0, samples: model.history.samples(for: $0.id)) }
        await render(Tile("Signal") {
            SignalGraph(series: Array(graphed), connection: model.history.connection, end: model.lastScan, cursor: 0.55)
        }.frame(width: 900, height: 190).padding(12).background(Palette.window).dashboard(), name: "graph-cursor", appearance: .darkAqua)
        await renderAbout()
        guard includeOnboarding else { return }
        await renderOnboarding(to: directory.appendingPathComponent("onboarding"))
    }

    /// The shared About window's content in light and dark; it follows the system appearance.
    private func renderAbout() async {
        for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let host = NSHostingView(rootView: MaclovingAboutView())
            let window = OffscreenWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                                         styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.appearance = NSAppearance(named: appearance)
            window.contentView = host
            await capture(window, size: host.fittingSize, "about-\(label)")
        }
    }

    /// Every onboarding page (`01-welcome-dark.png`, …; the app is always dark), hosted the way the kit's onboarding
    /// window hosts it (600 × 500, hidden title bar, no minimise or zoom), but never shown.
    private func renderOnboarding(to folder: URL) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pages = Onboarding.pages(model: model)
        for (index, page) in pages.enumerated() {
            for (label, appearance) in [("dark", NSAppearance.Name.darkAqua)] {
                let flow = OnboardingFlow(pages: pages, startAt: index)
                let window = OffscreenWindow(contentRect: CGRect(origin: .zero, size: CGSize(width: 600, height: 500)),
                                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.standardWindowButton(.miniaturizeButton)?.isHidden = true
                window.standardWindowButton(.zoomButton)?.isHidden = true
                window.appearance = NSAppearance(named: appearance)
                window.contentView = NSHostingView(rootView: MaclovingOnboardingView(flow: flow, style: Onboarding.style))
                // Long enough for a live illustration to finish its entrance.
                try? await Task.sleep(for: .milliseconds(1600))
                guard let frameView = window.contentView?.superview else { continue }
                frameView.layoutSubtreeIfNeeded()
                guard let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { continue }
                frameView.cacheDisplay(in: frameView.bounds, to: rep)
                let name = String(format: "%02d-%@-%@.png", index + 1, page.id, label)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name))
            }
        }
    }

    private func capture(_ window: NSWindow, size: CGSize, _ name: String) async {
        try? await Task.sleep(for: .milliseconds(400))
        window.setContentSize(size)
        try? await Task.sleep(for: .milliseconds(400))
        guard let view = window.contentView?.superview else { return }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("\(name).png"))
    }

    private func render<V: View>(_ view: V, name: String, appearance: NSAppearance.Name) async {
        let host = NSHostingView(rootView: view.environment(\.textScale, model.textSize.scale))
        let window = OffscreenWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        window.appearance = NSAppearance(named: appearance)
        window.setContentSize(host.fittingSize)
        try? await Task.sleep(for: .milliseconds(500))
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("\(name).png"))
        }
    }
}

/// A window that is never ordered in but draws as the key window, so controls show their active colours.
final class OffscreenWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}
#endif
