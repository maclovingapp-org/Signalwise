import MaclovingOnboarding
import SwiftUI

/// Settings, in the Macloving Settings layout: a persistent category sidebar with search on the left, and the
/// selected page on the right with a compact title and grouped native controls, in the app's dark look. Changes apply immediately.
struct SettingsView: View {
    @Bindable var model: AppModel
    @State var category: SettingsCategory = .scanning
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 196)
            page
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 700, height: 470)
        .background { WindowSurface() }
        // No title bar band: the window buttons sit over the sidebar, which leaves room for them.
        .ignoresSafeArea(.container, edges: .top)
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .dashboard()
        .onChange(of: query) { _, _ in
            if let first = matches.first, !matches.contains(category) { category = first }
        }
    }

    // MARK: Sidebar

    private var matches: [SettingsCategory] {
        SettingsCategory.allCases.filter { !$0.items(matching: query).isEmpty }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: 6) {
                Image(systemName: Glyph.search.symbolName).foregroundStyle(Palette.ink3).accessibilityHidden(true)
                TextField("Search", text: $query, prompt: Text("Search").foregroundStyle(Palette.ink3))
                    .textFieldStyle(.plain)
                    .type(.body)
                    .focused($searchFocused)
                    .onExitCommand { query = "" }
                    .accessibilityLabel("Search settings")
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: Glyph.clear.symbolName).foregroundStyle(Palette.ink3) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Palette.inset, in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).strokeBorder(searchFocused ? Palette.focus : Palette.rule, lineWidth: 1))
            .padding(.bottom, Space.xs)
            ForEach(matches) { item in
                SidebarRow(title: item.title, symbol: item.symbol, selected: item == category) { category = item }
            }
            if matches.isEmpty {
                Text("No settings match \u{201C}\(query)\u{201D}.").type(.caption).foregroundStyle(Palette.ink2)
                    .padding(.horizontal, Space.s)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.top, 40)
        .padding(.bottom, 10)
        .frame(maxHeight: .infinity)
        .tileSurface()
        .padding([.leading, .vertical], 8)
    }

    // MARK: Pages

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                Text(category.title).type(.title).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                switch category {
                case .scanning: scanning
                case .display: display
                case .privacy: privacy
                case .help: help
                }
            }
            .frame(maxWidth: 460, alignment: .leading)
            .padding(.horizontal, Space.xl)
            .padding(.top, 42)
            .padding(.bottom, Space.l)
        }
    }

    private func shows(_ title: String) -> Bool {
        category.items(matching: query).contains(title)
    }

    @ViewBuilder private var scanning: some View {
        SettingsGroup {
            if shows("Scan every") {
                SettingsRow(title: "Scan every", note: "Each scan pauses Wi-Fi traffic for a moment, so longer intervals disturb calls less.") {
                    Segmented(label: "Scan every", options: AppModel.intervals.map { .init(value: $0, title: "\($0) s") },
                              selection: $model.scanInterval)
                        .fixedSize()
                }
            }
            if shows("Keep scanning when the window is hidden") {
                SettingsRow(title: "Keep scanning when the window is hidden", note: "Off by default. Scans only run while you can see Signalwise.") {
                    Toggle("Keep scanning when the window is hidden", isOn: $model.scanInBackground).toggleStyle(.switch).labelsHidden()
                }
            }
        }
    }

    @ViewBuilder private var display: some View {
        SettingsGroup {
            if shows("Text size") {
                SettingsRow(title: "Text size", note: nil) {
                    Picker("Text size", selection: $model.textSize) {
                        ForEach(TextSize.allCases) { Text($0.name).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
            }
            if shows("Hide faint networks") {
                SettingsRow(title: "Hide faint networks", note: "Hides networks weaker than \(Format.dBmUnit(-88)) from the table.") {
                    Toggle("Hide faint networks", isOn: $model.hideFaint).toggleStyle(.switch).labelsHidden()
                }
            }
            if shows("Show signal in the menu bar") {
                SettingsRow(title: "Show signal in the menu bar", note: "Your connection's signal, updated by macOS without scanning.") {
                    Toggle("Show signal in the menu bar", isOn: $model.showMenuBar).toggleStyle(.switch).labelsHidden()
                }
            }
        }
    }

    @ViewBuilder private var privacy: some View {
        SettingsGroup {
            SettingsRow(title: "Location", note: "macOS reveals Wi-Fi names, addresses and beacon details only to apps with Location access. Signalwise never reads, stores or sends your location, and makes no network connections of its own.") {
                VStack(alignment: .trailing, spacing: Space.xs) {
                    Label(model.location.status.name, systemImage: model.location.isAllowed ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .type(.label)
                        .foregroundStyle(model.location.isAllowed ? Palette.good : Palette.warn)
                    if !model.location.isAllowed {
                        Button(model.location.status == .notDetermined ? "Allow Location" : "Open System Settings") { model.location.requestOrOpenSettings() }
                            .buttonStyle(PillButtonStyle(tint: Palette.warn, compact: true))
                            .disabled(model.location.status == .restricted)
                    }
                }
                .fixedSize()
            }
        }
    }

    @ViewBuilder private var help: some View {
        SettingsGroup {
            SettingsRow(title: "Welcome", note: "The short introduction shown on first launch. Also in Help › Welcome to Signalwise.") {
                Button("Show Welcome Again") {
                    MaclovingOnboarding.show(style: Onboarding.style) { Onboarding.pages(model: model) }
                }
                .buttonStyle(PillButtonStyle(compact: true))
            }
        }
    }
}

/// The Settings categories, with the rows each one holds (for search).
enum SettingsCategory: String, CaseIterable, Identifiable {
    case scanning, display, privacy, help
    var id: String { rawValue }

    var title: String {
        switch self {
        case .scanning: "Scanning"
        case .display: "Display"
        case .privacy: "Privacy"
        case .help: "Help"
        }
    }

    var symbol: String {
        switch self {
        case .scanning: "dot.radiowaves.left.and.right"
        case .display: "textformat.size"
        case .privacy: "hand.raised"
        case .help: "questionmark.circle"
        }
    }

    /// Row titles and extra words people might search for.
    private var rows: [(title: String, keywords: String)] {
        switch self {
        case .scanning: [("Scan every", "interval seconds scan frequency"), ("Keep scanning when the window is hidden", "background")]
        case .display: [("Text size", "font larger smaller"), ("Hide faint networks", "weak filter table"), ("Show signal in the menu bar", "menu bar readout status")]
        case .privacy: [("Location", "names permission privacy access")]
        case .help: [("Welcome", "onboarding introduction tour help")]
        }
    }

    /// The rows matching a search; every row when the search is empty. A category name matches all its rows.
    func items(matching query: String) -> [String] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty, !title.lowercased().contains(q) else { return rows.map(\.title) }
        return rows.filter { ($0.title + " " + $0.keywords).lowercased().contains(q) }.map(\.title)
    }
}

/// One row of the compact Macloving sidebar: 13 pt label, 14 pt symbol in an 18 pt column, 8 pt gap, 28 pt tall,
/// 8 pt selection corners.
struct SidebarRow: View {
    let title: String
    let symbol: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 14)).frame(width: 18).foregroundStyle(selected ? Palette.accent : Palette.ink2)
                Text(title).type(.body, weight: selected ? .semibold : .regular).foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(selected ? Palette.selection : (hovering ? Palette.hover : .clear), in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// A group of settings rows on one rounded card, sized to its content.
struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { Rule().padding(.horizontal, Metrics.tilePadding) }
                    row
                }
            }
        }
        .tileSurface(radius: 16)
    }
}

/// A settings row: the label and its note on the leading side, the control trailing, centred vertically.
struct SettingsRow<Control: View>: View {
    let title: String
    let note: String?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: Space.l) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).type(.body).foregroundStyle(Palette.ink)
                if let note {
                    Text(note).type(.caption).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control
        }
        .padding(.horizontal, Metrics.tilePadding)
        .padding(.vertical, Space.m)
    }
}

/// The menu bar readout: the connection's signal as a template image and number.
struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        let image = Glyph.wave.templateImage()
        if let connection = model.connection, connection.isAssociated {
            Image(nsImage: image)
            Text(Format.dBm(connection.rssi))
        } else {
            Image(nsImage: image)
        }
    }
}

/// The menu bar panel: the connection verdict and readings, and a way back to the window.
struct MenuBarReadout: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            ConnectionPanel(model: model).tileSurface()
            HStack {
                Button("Open Signalwise") {
                    openWindow(id: "main")
                    NSApp.activate()
                }
                .buttonStyle(PillButtonStyle(tint: Palette.mint))
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(PillButtonStyle())
            }
        }
        .padding(12)
        .frame(width: 340)
        .background(Palette.window)
        .dashboard()
    }
}
