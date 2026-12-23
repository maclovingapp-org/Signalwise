import AppKit
import SignalwiseCore
import SwiftUI

/// The table of nearby networks: sortable columns with monospaced digits, one colour swatch per
/// network (the same colour as in the chart and graph), keyboard and VoiceOver navigation, drag out as CSV.
struct NetworkTable: View {
    @Bindable var model: AppModel
    var focus: FocusState<Bool>.Binding
    @Environment(\.textScale) private var textScale

    var body: some View {
        GeometryReader { proxy in
            let columns = TableLayout.columns(for: proxy.size.width, scale: textScale)
            VStack(spacing: 0) {
                header(columns)
                Rule()
                ScrollViewReader { scroller in
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(model.visibleNetworks.enumerated()), id: \.element.id) { index, network in
                                NetworkRow(network: network, columns: columns, model: model,
                                           next: index + 1 < model.visibleNetworks.count ? model.visibleNetworks[index + 1].id : nil)
                                    .id(network.id)
                            }
                        }
                    }
                    .scrollIndicators(.automatic)
                    .contentMargins(.bottom, 10, for: .scrollContent)
                    .onChange(of: model.anchorID) { _, id in
                        if let id { scroller.scrollTo(id) }
                    }
                }
            }
            .focusable()
            .focused(focus)
            .focusEffectDisabled()
            .overlay {
                RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                    .strokeBorder(Palette.focus, lineWidth: Metrics.focusRing)
                    .opacity(focus.wrappedValue ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                model.moveSelection(by: press.key == .upArrow ? -1 : 1, extending: press.modifiers.contains(.shift))
                return .handled
            }
            .onKeyPress(keys: [.home, .end]) { press in
                model.moveSelection(by: press.key == .home ? -10_000 : 10_000)
                return .handled
            }
            .onKeyPress(.return) {
                guard !model.selection.isEmpty else { return .ignored }
                model.sideTab = .details
                model.showsSidePanel = true
                return .handled
            }
            .onKeyPress(.space) {
                model.togglePinSelection()
                return .handled
            }
            .onCommand(#selector(NSResponder.selectAll(_:))) { model.selectAll() }
            .onCopyCommand {
                let rows = model.selectedNetworks
                guard !rows.isEmpty else { return [] }
                return [NSItemProvider(object: model.text(for: rows) as NSString)]
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Networks")
            .accessibilityValue("\(model.visibleNetworks.count) shown, \(model.selection.count) selected")
        }
    }

    private func header(_ columns: [TableLayout.Column]) -> some View {
        HStack(spacing: 0) {
            ForEach(columns) { column in
                if let key = column.key {
                    Button { model.sort(by: key) } label: {
                        HStack(spacing: 2) {
                            if column.alignment == .trailing { Spacer(minLength: 0) }
                            Text(column.title).lineLimit(1)
                            if model.sortKey == key {
                                GlyphView(glyph: model.sortAscending ? .sortUp : .sortDown, size: 11)
                            }
                            if column.alignment == .leading { Spacer(minLength: 0) }
                        }
                        .type(.tableHeader)
                        .foregroundStyle(model.sortKey == key ? Palette.ink : Palette.ink2)
                        .padding(.horizontal, TableLayout.cellPadding)
                        .frame(width: column.width, height: 28)
                        .frame(maxWidth: column.width == nil ? .infinity : nil)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Sort by \(column.title)")
                    .accessibilityValue(model.sortKey == key ? (model.sortAscending ? "ascending" : "descending") : "")
                } else {
                    Color.clear.frame(width: column.width, height: 28).accessibilityHidden(true)
                }
            }
        }
        .padding(.horizontal, TableLayout.rowInset + 4)
    }
}

/// Column widths, and which columns fit.
enum TableLayout {
    static let cellPadding: CGFloat = 6
    static let rowInset: CGFloat = 6

    struct Column: Identifiable {
        let id: String
        let key: AppModel.SortKey?
        let title: String
        let width: CGFloat?
        let alignment: HorizontalAlignment
        /// Lower priorities are hidden first when the table is narrow.
        let priority: Int
    }

    static func columns(for width: CGFloat, scale: CGFloat) -> [Column] {
        let s = max(1, scale)
        var all: [Column] = [
            Column(id: "swatch", key: nil, title: "", width: 22, alignment: .center, priority: 100),
            Column(id: "name", key: .name, title: "Name", width: nil, alignment: .leading, priority: 100),
            Column(id: "address", key: .address, title: "Address", width: 142 * s, alignment: .leading, priority: 1),
            Column(id: "maker", key: .maker, title: "Maker", width: 116 * s, alignment: .leading, priority: 3),
            Column(id: "band", key: .band, title: "Band", width: 50 * s, alignment: .trailing, priority: 9),
            Column(id: "channel", key: .channel, title: "Channel", width: 66 * s, alignment: .trailing, priority: 10),
            Column(id: "width", key: .width, title: "Width", width: 56 * s, alignment: .trailing, priority: 6),
            Column(id: "signal", key: .signal, title: "Signal", width: 112 * s, alignment: .trailing, priority: 10),
            Column(id: "noise", key: .noise, title: "Noise", width: 56 * s, alignment: .trailing, priority: 2),
            Column(id: "snr", key: .snr, title: "SNR", width: 46 * s, alignment: .trailing, priority: 5),
            Column(id: "security", key: .security, title: "Security", width: 124 * s, alignment: .leading, priority: 8),
            Column(id: "generation", key: .generation, title: "Wi-Fi", width: 52 * s, alignment: .trailing, priority: 7),
            Column(id: "seen", key: .lastSeen, title: "Seen", width: 56 * s, alignment: .trailing, priority: 4),
        ]
        let minimumName: CGFloat = 150 * s
        func fixed(_ columns: [Column]) -> CGFloat { columns.compactMap(\.width).reduce(0, +) + rowInset * 2 + 14 }
        while fixed(all) + minimumName > width, let drop = all.filter({ $0.priority < 100 }).min(by: { $0.priority < $1.priority }) {
            all.removeAll { $0.id == drop.id }
        }
        return all
    }
}

struct NetworkRow: View {
    let network: NetworkRecord
    let columns: [TableLayout.Column]
    let model: AppModel
    /// The row below, which shares the hairline between them.
    let next: String?
    @State private var hovering = false

    private var isSelected: Bool { model.selection.contains(network.id) }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(columns) { column in
                cell(column)
                    .padding(.horizontal, TableLayout.cellPadding)
                    .frame(width: column.width, alignment: Alignment(horizontal: column.alignment, vertical: .center))
                    .frame(maxWidth: column.width == nil ? .infinity : nil, alignment: Alignment(horizontal: column.alignment, vertical: .center))
            }
        }
        .padding(.horizontal, TableLayout.rowInset)
        .frame(height: Metrics.rowHeight)
        .background(background, in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
        .overlay(alignment: .bottom) {
            // Hidden beside a highlighted row, so it never cuts across the rounded highlight.
            if next != nil && !isHighlighted && !isNextHighlighted { Rule().opacity(0.7).padding(.horizontal, TableLayout.rowInset + 6) }
        }
        .padding(.horizontal, 4)
        .opacity(network.age(at: model.lastScan ?? network.lastSeen) > 1 ? 0.6 : 1)
        .contentShape(Rectangle())
        .onHover { inside in
            hovering = inside
            model.hoveredID = inside ? network.id : (model.hoveredID == network.id ? nil : model.hoveredID)
        }
        .onTapGesture {
            let flags = NSEvent.modifierFlags
            model.select(network.id, extending: flags.contains(.command), range: flags.contains(.shift))
            if NSApp.currentEvent?.clickCount == 2 {
                model.sideTab = .details
                model.showsSidePanel = true
            }
        }
        .onDrag {
            let rows = isSelected ? model.selectedNetworks : [network]
            let provider = NSItemProvider(object: model.text(for: rows) as NSString)
            provider.suggestedName = model.exportFileName
            return provider
        }
        .contextMenu {
            Button(model.isPinned(network.id) ? "Remove from Graph" : "Keep in Graph") {
                if !isSelected { model.select(network.id) }
                model.togglePinSelection()
            }
            Button("Show Details") {
                model.select(network.id)
                model.sideTab = .details
                model.showsSidePanel = true
            }
            Divider()
            Button("Copy Row") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(model.text(for: [network]), forType: .string)
            }
            if let address = network.address {
                Button("Copy Address") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(address, forType: .string)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(network.accessibilitySummary)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
        .accessibilityAction { model.select(network.id) }
        .accessibilityAction(named: "Show details") {
            model.select(network.id)
            model.sideTab = .details
            model.showsSidePanel = true
        }
        .accessibilityAction(named: model.isPinned(network.id) ? "Remove from graph" : "Keep in graph") {
            model.select(network.id)
            model.togglePinSelection()
        }
    }

    private var background: Color {
        if isSelected { return Palette.selection }
        if hovering || model.hoveredID == network.id { return Palette.hover }
        return .clear
    }

    private var isHighlighted: Bool { isSelected || hovering || model.hoveredID == network.id }
    private var isNextHighlighted: Bool { next.map { model.selection.contains($0) || model.hoveredID == $0 } ?? false }

    @ViewBuilder
    private func cell(_ column: TableLayout.Column) -> some View {
        switch column.id {
        case "swatch":
            Swatch(color: Palette.network(network.colorIndex), size: 9, filled: model.isPinned(network.id))
        case "name":
            HStack(spacing: Space.xs + 2) {
                if network.isHidden { GlyphView(glyph: .hidden, size: 12).foregroundStyle(Palette.ink3) }
                Text(network.displayName)
                    .foregroundStyle(network.name == nil ? Palette.ink3 : Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if network.isCurrent {
                    Badge(text: "Connected", tint: Palette.mint)
                }
            }
            .type(.table, weight: network.isCurrent ? .semibold : nil)
        case "address":
            text(network.address ?? "Hidden by macOS", dim: network.address == nil, role: network.address == nil ? .table : .value)
        case "maker":
            text(network.isRandomizedAddress ? "Randomised" : (network.maker ?? (network.address == nil ? "–" : "Unknown")),
                 dim: network.maker == nil)
        case "band":
            text(network.band.rawValue, role: .value)
        case "channel":
            text("\(network.placement.primary)", role: .value)
        case "width":
            text(Format.width(network.placement, beacon: network.beacon), role: .value)
        case "signal":
            HStack(spacing: Space.s) {
                CapsuleMeter(fraction: Format.signalFraction(network.rssi), color: network.isCurrent ? Palette.mint : Palette.lime).frame(width: 56)
                Text(Format.dBm(network.rssi)).type(.value, weight: .semibold).foregroundStyle(Palette.ink)
                    .frame(minWidth: 28, alignment: .trailing)
            }
        case "noise":
            text(Format.dBm(network.noise), dim: network.noise == nil, role: .value)
        case "snr":
            text(Format.dB(network.snr), dim: network.snr == nil, role: .value)
        case "security":
            HStack(spacing: Space.xs) {
                if network.security.isWeak { GlyphView(glyph: .unlock, size: 12).foregroundStyle(Palette.bad) }
                Text(network.security.name).lineLimit(1)
                    .foregroundStyle(network.security.isWeak ? Palette.bad : network.security == .unknown ? Palette.ink3 : Palette.ink)
            }
            .type(.table)
        case "generation":
            text(network.generation?.shortName ?? "–", dim: network.generation == nil, role: .value)
        case "seen":
            text(Format.age(network.lastSeen, latest: model.lastScan), dim: true, role: .value)
        default:
            EmptyView()
        }
    }

    private func text(_ value: String, dim: Bool = false, role: TypeRole = .table) -> some View {
        Text(value).type(role).foregroundStyle(dim ? Palette.ink3 : Palette.ink).lineLimit(1)
    }
}
