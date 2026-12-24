import MaclovingKit
import MaclovingOnboarding
import SignalwiseCore
import SwiftUI

/// The app's identity, kept in one place: name, slug, bundle ID and Macloving access.
enum AppIdentity {
    static let name = "Signalwise"
    static let slug = "signalwise"
    static let bundleID = "com.macloving.signalwise"
}

@main
struct SignalwiseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var macloving: Macloving
    @State private var model: AppModel

    init() {
        // The one Macloving object for the app.
        let kit = Macloving(appSlug: AppIdentity.slug)
        let model = AppModel(source: DebugSupport.launchSource())
        _macloving = StateObject(wrappedValue: kit)
        _model = State(initialValue: model)
        DebugSupport.runLaunchTasks(model: model, macloving: kit)
    }

    var body: some Scene {
        Window(AppIdentity.name, id: "main") {
            MainWindow(model: model, macloving: macloving)
                .environment(\.textScale, model.textSize.scale)
                .onAppear {
                    guard !DebugSupport.suppressesOnboarding else { return }
                    MaclovingOnboarding.showIfNeeded(style: Onboarding.style) { Onboarding.pages(model: model) }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: Metrics.defaultWindow.width, height: Metrics.defaultWindow.height)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(DebugSupport.suppressesMainWindow ? .suppressed : .automatic)
        .commands {
            MaclovingCommands(macloving: macloving)
            MaclovingOnboardingCommand(style: Onboarding.style) { Onboarding.pages(model: model) }
            SignalwiseCommands(model: model)
        }

        Settings {
            SettingsView(model: model)
                .environment(\.textScale, model.textSize.scale)
        }
        .windowResizability(.contentSize)

        MenuBarExtra(isInserted: Binding(
            get: { model.showMenuBar },
            // MenuBarExtra writes this back on every update; writing an unchanged value would redraw the app again.
            set: { if model.showMenuBar != $0 { model.showMenuBar = $0 } }
        )) {
            MenuBarReadout(model: model)
                .environment(\.textScale, 1)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // With the menu bar readout on, Signalwise keeps running in the menu bar.
        !UserDefaults.standard.bool(forKey: "showMenuBar")
    }
}

struct SearchFocusKey: FocusedValueKey { typealias Value = FocusState<Bool>.Binding }
struct TableFocusKey: FocusedValueKey { typealias Value = FocusState<Bool>.Binding }

extension FocusedValues {
    var searchFocus: FocusState<Bool>.Binding? {
        get { self[SearchFocusKey.self] }
        set { self[SearchFocusKey.self] = newValue }
    }

    var tableFocus: FocusState<Bool>.Binding? {
        get { self[TableFocusKey.self] }
        set { self[TableFocusKey.self] = newValue }
    }
}

/// Every command, with its shortcut, in the native menu bar.
struct SignalwiseCommands: Commands {
    let model: AppModel
    @FocusedValue(\.searchFocus) private var searchFocus
    @FocusedValue(\.tableFocus) private var tableFocus
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Show Signalwise Window") { openWindow(id: "main") }.keyboardShortcut("0", modifiers: [.command])
        }
        CommandGroup(replacing: .importExport) {
            Button("Export Table as CSV…") { model.exportCSV() }
                .keyboardShortcut("e", modifiers: [.command])
                .disabled(model.visibleNetworks.isEmpty)
        }
        CommandGroup(after: .textEditing) {
            Button("Find") { searchFocus?.wrappedValue = true }.keyboardShortcut("f", modifiers: [.command])
            Button("Go to Table") { tableFocus?.wrappedValue = true }.keyboardShortcut("l", modifiers: [.command])
        }
        CommandMenu("Scan") {
            Button(model.isPaused ? "Resume Scanning" : "Pause Scanning") { model.isPaused.toggle() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Button("Scan Now") { model.scanNow() }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(model.isScanning)
            Picker("Scan Every", selection: Binding(get: { model.scanInterval }, set: { model.scanInterval = $0 })) {
                ForEach(AppModel.intervals, id: \.self) { Text("\($0) Seconds").tag($0) }
            }
            Divider()
            Button(model.selectedNetworks.allSatisfy { model.isPinned($0.id) } && !model.selection.isEmpty ? "Remove from Graph" : "Keep in Graph") {
                model.togglePinSelection()
            }
            .keyboardShortcut("g", modifiers: [.command])
            .disabled(model.selection.isEmpty)
            Button("Clear Graph") { model.clearGraph() }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(model.pinned.isEmpty)
            if model.location.status != .allowed {
                Divider()
                Button(model.location.status == .notDetermined ? "Show Network Names…" : "Open Location Settings…") {
                    model.location.requestOrOpenSettings()
                }
            }
            DebugSupport.Menu(model: model)
        }
        CommandGroup(after: .sidebar) {
            Picker("Chart Band", selection: Binding(get: { model.chartBand }, set: { model.chartBand = $0 })) {
                Text("2.4 GHz").tag(Band.ghz2_4).keyboardShortcut("1", modifiers: [.command])
                Text("5 GHz").tag(Band.ghz5).keyboardShortcut("2", modifiers: [.command])
                Text("6 GHz").tag(Band.ghz6).keyboardShortcut("3", modifiers: [.command])
            }
            Picker("Table Shows", selection: Binding(get: { model.tableBand }, set: { model.tableBand = $0 })) {
                Text("All Bands").tag(AppModel.TableBand.all)
                ForEach(Band.allCases, id: \.self) { Text("\($0.name) Only").tag(AppModel.TableBand.band($0)) }
            }
            Menu("Sort Table By") {
                ForEach(AppModel.SortKey.allCases) { key in
                    Button((model.sortKey == key ? "✓ " : "") + key.title) { model.sort(by: key) }
                }
            }
            Toggle("Hide Faint Networks", isOn: Binding(get: { model.hideFaint }, set: { model.hideFaint = $0 }))
            Divider()
            Button(model.showsSidePanel ? "Hide Side Panel" : "Show Side Panel") { model.showsSidePanel.toggle() }
                .keyboardShortcut("s", modifiers: [.command, .option])
            Button("Show Advice") { model.showsSidePanel = true; model.sideTab = .advice }
                .keyboardShortcut("a", modifiers: [.command, .option])
            Button("Show Details") { model.showsSidePanel = true; model.sideTab = .details }
                .keyboardShortcut("i", modifiers: [.command, .option])
            Button("Show Channels") { model.showsSidePanel = true; model.sideTab = .channels }
                .keyboardShortcut("c", modifiers: [.command, .option])
            Divider()
            Button("Bigger Text") { model.textSize = TextSize.allCases[min(TextSize.allCases.count - 1, (TextSize.allCases.firstIndex(of: model.textSize) ?? 1) + 1)] }
                .keyboardShortcut("+", modifiers: [.command])
            Button("Smaller Text") { model.textSize = TextSize.allCases[max(0, (TextSize.allCases.firstIndex(of: model.textSize) ?? 1) - 1)] }
                .keyboardShortcut("-", modifiers: [.command])
            Button("Standard Text Size") { model.textSize = .standard }
        }
    }
}
