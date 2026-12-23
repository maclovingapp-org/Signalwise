import AppKit
import MaclovingKit
import SignalwiseCore
import SwiftUI

/// The main window: a black surface with graphite tiles. A 30-point strip holds the window buttons, then the top bar,
/// then the channel chart, signal graph and table on the left and the connection and inspector tiles on the right.
struct MainWindow: View {
    @Bindable var model: AppModel
    @ObservedObject var macloving: Macloving
    @FocusState private var searchFocused: Bool
    @FocusState private var tableFocused: Bool
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            TopBar(model: model, searchFocused: $searchFocused)
                .padding(.bottom, Space.m)
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, Metrics.titleStrip)
        .padding([.leading, .trailing, .bottom], Metrics.windowMargin)
        .ignoresSafeArea()
        .background { WindowSurface() }
        .dashboard()
        .frame(minWidth: Metrics.minWindow.width, minHeight: Metrics.minWindow.height)
        .onAppear { model.undoManager = undoManager }
        .background(WindowVisibilityReader { model.windowVisible = $0 })
        .focusedSceneValue(\.searchFocus, $searchFocused)
        .focusedSceneValue(\.tableFocus, $tableFocused)
        .animation(Motion.settle(reduceMotion), value: model.showsSidePanel)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .noHardware:
            PanelMessage(glyph: .wave, title: "No Wi-Fi hardware",
                         message: "Signalwise reads this Mac's Wi-Fi, but this Mac has no Wi-Fi interface it can use.")
        default:
            // The inspector takes part in the width allocation: the main column gets what is left after the
            // inspector and one gap, so nothing is drawn over the table.
            HStack(alignment: .top, spacing: Metrics.tileGap) {
                VStack(spacing: Metrics.tileGap) {
                    if !model.namesRevealed && !model.allNetworks.isEmpty || model.location.status == .denied {
                        LocationBanner(model: model)
                    }
                    chartPanel
                    graphPanel
                    tablePanel
                }
                .frame(minWidth: 560)
                if model.showsSidePanel {
                    SidePanel(model: model)
                        .frame(width: Metrics.sidePanelWidth)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
    }

    private var chartPanel: some View {
        Tile("Channels") {
            Segmented(label: "Chart band", options: Band.allCases.map { .init(value: $0, title: $0.name, count: model.count(on: $0)) },
                      selection: $model.chartBand)
        } content: {
            let networks = model.allNetworks.filter { $0.band == model.chartBand }
            ZStack {
                ChannelChart(band: model.chartBand, networks: networks, selection: model.selection, hoveredID: model.hoveredID,
                             onHover: { model.hoveredID = $0 },
                             onSelect: { id, extending in model.select(id, extending: extending) },
                             loads: model.plans[model.chartBand]?.loads ?? [])
                if networks.isEmpty { chartMessage }
            }
        }
        .frame(minHeight: 200)
        .layoutPriority(1)
    }

    @ViewBuilder
    private var chartMessage: some View {
        switch model.state {
        case .starting where model.allNetworks.isEmpty, .scanning where model.allNetworks.isEmpty:
            PanelMessage(glyph: .scan, title: "Scanning", message: "The first scan takes a few seconds. Wi-Fi traffic pauses briefly while it runs.") {
                ProgressView().controlSize(.small)
            }
        case let .failed(reason) where model.allNetworks.isEmpty:
            PanelMessage(glyph: .warning, title: "The scan didn't work", message: reason, tint: Palette.bad) {
                Button("Try Again") { model.scanNow() }
            }
        default:
            if model.connection?.isPoweredOn == false {
                PanelMessage(glyph: .wave, title: "Wi-Fi is off", message: "Turn on Wi-Fi in Control Center to see the networks around you.")
            } else if model.state == .hidden && model.allNetworks.isEmpty {
                PanelMessage(glyph: .pause, title: "Not scanning", message: "Signalwise scans while its window is visible.")
            } else if model.state == .paused && model.allNetworks.isEmpty {
                PanelMessage(glyph: .pause, title: "Paused", message: "Resume to scan.") {
                    Button("Resume") { model.isPaused = false }
                }
            } else if !model.allNetworks.isEmpty {
                PanelMessage(glyph: .wave, title: "Nothing on \(model.chartBand.name)",
                             message: model.chartBand == .ghz6 && model.connection?.supportsSixGHz == false
                                ? "This Mac's Wi-Fi can't receive 6 GHz."
                                : "No network was seen on this band in the last few minutes.")
            }
        }
    }

    private var graphPanel: some View {
        Tile("Signal over time") {
            HStack(spacing: Space.s) {
                Legend(model: model)
                if !model.pinned.isEmpty {
                    Button("Clear") { model.clearGraph() }
                        .buttonStyle(PillButtonStyle(compact: true))
                        .help("Remove every kept network from the graph")
                }
            }
        } content: {
            let series = model.graphedIDs.compactMap { id in model.network(id).map { ($0, model.history.samples(for: id)) } }
            ZStack {
                SignalGraph(series: series, connection: model.history.connection, end: model.lastScan)
                if series.isEmpty && model.history.connection.count < 2 {
                    Text("Select networks in the table to follow their signal. Space keeps them in the graph.")
                        .type(.caption).foregroundStyle(Palette.ink2)
                        .padding(.horizontal, Space.m).padding(.vertical, Space.s)
                        .background(Palette.raised, in: Capsule())
                }
            }
        }
        .frame(height: 146)
    }

    private var tablePanel: some View {
        Tile("Networks") {
            HStack(spacing: Space.s) {
                Text(tableCount).type(.caption).foregroundStyle(Palette.ink2).fixedSize()
                Segmented(label: "Table band", options: [.init(value: AppModel.TableBand.all, title: "All")] + Band.allCases.map { .init(value: .band($0), title: $0.name) },
                          selection: $model.tableBand)
            }
        } content: {
            ZStack {
                NetworkTable(model: model, focus: $tableFocused)
                if model.visibleNetworks.isEmpty && !model.allNetworks.isEmpty {
                    PanelMessage(glyph: .search, title: "No matches", message: "No network matches the search or the band filter.") {
                        Button("Show All") { model.search = ""; model.tableBand = .all; model.hideFaint = false }
                    }
                }
            }
        }
        .frame(minHeight: 180)
        .layoutPriority(2)
    }

    private var tableCount: String {
        let shown = model.visibleNetworks.count
        let all = model.allNetworks.count
        return shown == all ? "\(all) \(all == 1 ? "network" : "networks")" : "\(shown) of \(all)"
    }
}

/// The graph legend: one chip per graphed network.
struct Legend: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: Space.xs) {
                HStack(spacing: 2) { ForEach(0..<3, id: \.self) { _ in Circle().fill(Palette.ink2).frame(width: 2.5, height: 2.5) } }
                Text("You").type(.caption).foregroundStyle(Palette.ink2)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Dotted line: your connection")
            ForEach(model.graphedIDs.prefix(5), id: \.self) { id in
                if let network = model.network(id) {
                    HStack(spacing: 7) {
                        Swatch(color: Palette.network(network.colorIndex), size: 8, filled: model.isPinned(id))
                        Text(network.displayName).type(.caption).foregroundStyle(Palette.ink2).lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if model.graphedIDs.count > 5 {
                Text("+\(model.graphedIDs.count - 5)").type(.caption).foregroundStyle(Palette.ink2)
            }
        }
    }
}

/// The top bar: the title with the scan status, then Scan Now and Pause (the two tinted buttons), Export, the
/// inspector switch and search.
struct TopBar: View {
    @Bindable var model: AppModel
    var searchFocused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: Metrics.barSpacing) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Signalwise").type(.title).foregroundStyle(Palette.ink)
                StatusReadout(model: model)
            }
            .padding(.leading, 4)
            .layoutPriority(1)
            Spacer(minLength: 8)
            Button { model.scanNow() } label: { GlyphLabel(title: "Scan Now", glyph: .scan) }
                .buttonStyle(PillButtonStyle(tint: Palette.mint))
                .disabled(model.isScanning)
                .help(model.isScanning ? "A scan is running" : "Scan now (⌘R)")
            BarIconButton(title: model.isPaused ? "Resume" : "Pause", glyph: model.isPaused ? .play : .pause,
                          help: model.isPaused ? "Resume scanning (⇧⌘P)" : "Pause scanning (⇧⌘P)",
                          tint: model.isPaused ? Palette.yellow : Palette.bad) {
                model.isPaused.toggle()
            }
            Button { model.exportCSV() } label: { GlyphLabel(title: "Export", glyph: .export) }
                .buttonStyle(PillButtonStyle())
                .disabled(model.visibleNetworks.isEmpty)
                .help(model.visibleNetworks.isEmpty ? "Nothing to export yet" : "Export the table as CSV (⌘E)")
            BarIconButton(title: model.showsSidePanel ? "Hide Inspector" : "Show Inspector", glyph: .sidebar,
                          help: model.showsSidePanel ? "Hide the inspector (⌥⌘S)" : "Show the inspector (⌥⌘S)") {
                model.showsSidePanel.toggle()
            }
            SearchField(text: $model.search, prompt: "Name, address or maker", focus: searchFocused)
        }
        .frame(height: Metrics.barControlHeight)
    }
}

/// "Every 20 s · Last scan 22:41:07" with a status mark.
struct StatusReadout: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 5) {
            ZStack {
                Circle().fill(color).frame(width: 6, height: 6)
                if model.isScanning && !reduceMotion {
                    Circle().stroke(color.opacity(0.5), lineWidth: 1.5).frame(width: 11, height: 11)
                        .phaseAnimator([false, true]) { content, phase in
                            content.scaleEffect(phase ? 1.15 : 0.7).opacity(phase ? 0 : 1)
                        } animation: { _ in .easeOut(duration: 0.9) }
                }
            }
            .frame(width: 11, height: 11)
            Text(text).type(.caption).foregroundStyle(Palette.ink2).lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    private var color: Color {
        switch model.state {
        case .scanning, .starting: Palette.accent
        case .idle: Palette.good
        case .failed, .noHardware: Palette.bad
        case .paused, .hidden: Palette.ink3
        }
    }

    private var text: String {
        let last = model.lastScan.map { " · Last scan \(Format.time($0))" } ?? ""
        // Screenshots show the window as people see it, without the debug recording name. Release builds have
        // no fixtures, so no source name either.
        #if DEBUG
        let source = model.isUsingFixture && !model.isFrozenForSnapshots ? " · \(model.source.label)" : ""
        #else
        let source = ""
        #endif
        switch model.state {
        case .starting, .scanning: return "Scanning…" + last + source
        case .idle: return "Every \(model.scanInterval) s" + last + source
        case .paused: return "Paused" + last
        case .hidden: return "Not scanning while hidden" + last
        case .failed: return "Last scan failed" + last
        case .noHardware: return "No Wi-Fi hardware"
        }
    }
}

/// Explains the reduced view without Location access, and offers the way to grant it.
struct LocationBanner: View {
    let model: AppModel

    var body: some View {
        HStack(alignment: .center, spacing: Space.m) {
            Image(systemName: Glyph.location.symbolName).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.warn)
                .frame(width: 32, height: 32).background(Palette.warn.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Names and access point details are hidden").type(.headline).foregroundStyle(Palette.ink)
                Text(message).type(.caption).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.m)
            Button(model.location.status == .notDetermined ? "Show Names" : "Open Location Settings") {
                model.location.requestOrOpenSettings()
            }
            .buttonStyle(PillButtonStyle(tint: Palette.warn, compact: true))
            .disabled(model.location.status == .restricted)
        }
        .padding(.horizontal, Metrics.tilePadding)
        .padding(.vertical, 10)
        .tileSurface()
        .accessibilityElement(children: .contain)
    }

    private var message: String {
        switch model.location.status {
        case .restricted:
            "This Mac's settings block Location for apps. Channels and signal still show."
        case .denied:
            "macOS reveals Wi-Fi names only to apps with Location access. Turn on Signalwise in Privacy & Security › Location Services. It never reads your location."
        default:
            "macOS reveals Wi-Fi names only to apps with Location access. Signalwise never reads, stores or sends your location. Channels and signal show either way."
        }
    }
}

/// Reports whether the window is on screen and not hidden behind others, so scans stop when nobody sees them.
struct WindowVisibilityReader: NSViewRepresentable {
    let onChange: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> VisibilityView {
        let view = VisibilityView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ nsView: VisibilityView, context: Context) {
        nsView.onChange = onChange
    }

    final class VisibilityView: NSView {
        var onChange: (@MainActor (Bool) -> Void)?
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { onChange?(false); return }
            window.setFrameAutosaveName("SignalwiseMain")
            let names: [Notification.Name] = [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                                              NSWindow.didDeminiaturizeNotification, NSWindow.willCloseNotification]
            for name in names {
                let closing = name == NSWindow.willCloseNotification
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.report(closing: closing) }
                })
            }
            report(closing: false)
        }

        private func report(closing: Bool) {
            guard let window else { return }
            onChange?(!closing && window.occlusionState.contains(.visible) && !window.isMiniaturized)
        }
    }
}
