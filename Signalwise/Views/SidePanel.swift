import SignalwiseCore
import SwiftUI

/// The right column: your connection on one tile, then the inspector tile with its Advice, Channels and Details
/// tabs. The tabs stay put while the body scrolls.
struct SidePanel: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: Metrics.tileGap) {
            ConnectionPanel(model: model)
                .tileSurface()
            VStack(alignment: .leading, spacing: 0) {
                Segmented(label: "Inspector",
                          options: [.init(value: AppModel.SideTab.advice, title: "Advice", glyph: .advice),
                                    .init(value: .channels, title: "Channels", glyph: .channels),
                                    .init(value: .details, title: "Details", glyph: .details)],
                          selection: $model.sideTab, fills: true)
                    .padding(10)
                // The body swaps at once; only the selected tab moves, so two pages never show on top of each other.
                Group {
                    switch model.sideTab {
                    case .advice: AdviceList(model: model)
                    case .channels: ChannelPlanView(model: model)
                    case .details: NetworkInspector(model: model)
                    }
                }
                .transaction(value: model.sideTab) { $0.animation = nil }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .tileSurface()
        }
    }
}

/// The current connection: the signal on a dot gauge, a plain-language verdict and the readings behind it.
struct ConnectionPanel: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(spacing: Space.s) {
                    Text("Your Connection").type(.headline).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: Space.s)
                    if let network = model.currentNetwork, model.connection?.isAssociated == true {
                        Text(network.displayName).type(.caption).foregroundStyle(Palette.ink2).lineLimit(1).help(network.displayName)
                    }
                }
                if let connection = model.connection, connection.isAssociated {
                    gauge(connection)
                }
                verdict
            }
            .padding(.horizontal, Metrics.tilePadding)
            .padding(.top, 13)
            .padding(.bottom, Space.m)
            if let connection = model.connection, connection.isAssociated {
                Rule()
                readings(connection)
                Rule()
                details(connection).padding(.horizontal, Metrics.tilePadding).padding(.vertical, 10)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var verdictColor: Color {
        switch model.verdict.grade {
        case .excellent, .good: Palette.good
        case .fair: Palette.yellow
        case .poor: Palette.bad
        case .disconnected, .off: Palette.ink2
        }
    }

    private func gauge(_ connection: ConnectionInfo) -> some View {
        DotArcGauge(outer: Format.signalFraction(connection.rssi), inner: Double(connection.snr ?? 0) / 50, color: verdictColor)
            .frame(height: 122)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottom) {
                VStack(spacing: 0) {
                    Overline(text: "Signal")
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(Format.dBm(connection.rssi)).type(.hero).foregroundStyle(Palette.ink)
                        Text("dBm").type(.caption).foregroundStyle(Palette.ink2)
                    }
                    // Centred on the number: the unit hangs to its right.
                    .padding(.leading, 26)
                }
                .padding(.bottom, 8)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Signal \(Format.dBmUnit(connection.rssi).replacingOccurrences(of: "\u{2212}", with: "minus "))")
            .help("Outer dots: signal. Inner dots: signal above noise.")
    }

    private var verdict: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Circle().fill(verdictColor).frame(width: 6, height: 6)
                Text(model.verdict.headline).type(.title).foregroundStyle(verdictColor)
            }
            Text(model.verdict.explanation).type(.caption).foregroundStyle(Palette.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Connection: \(model.verdict.headline). \(model.verdict.explanation)")
    }

    private func readings(_ connection: ConnectionInfo) -> some View {
        HStack(spacing: 0) {
            Reading(label: "Noise", glyph: .noise, value: Format.dBm(connection.noise < 0 ? connection.noise : nil), unit: "dBm")
            Rectangle().fill(Palette.rule).frame(width: 1)
            Reading(label: "SNR", glyph: .wave, value: Format.dB(connection.snr), unit: "dB")
            Rectangle().fill(Palette.rule).frame(width: 1)
            Reading(label: "Rate", glyph: .speed, value: connection.transmitRate > 0 ? "\(Int(connection.transmitRate.rounded()))" : "–", unit: "Mb/s")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func details(_ connection: ConnectionInfo) -> some View {
        let network = model.currentNetwork
        let items: [(String, String)] = [
            ("Channel", connection.channel.map { "\($0)" } ?? "–"),
            ("Band", connection.band?.name ?? "–"),
            ("Width", connection.width.map { "\($0.rawValue) MHz" } ?? "–"),
            ("Security", (network?.security ?? connection.security)?.name ?? "–"),
            ("Wi-Fi", (network?.generation ?? connection.generation)?.shortName ?? "–"),
        ]
        return FlowRow(spacing: 12, lineSpacing: 3) {
            ForEach(items, id: \.0) { item in
                HStack(spacing: Space.xs) {
                    Text(item.0).type(.caption).foregroundStyle(Palette.ink3)
                    Text(item.1).type(.caption, weight: .medium).foregroundStyle(Palette.ink)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// One cell of the reading strip: a symbol and label over a number and its unit.
struct Reading: View {
    let label: String
    let glyph: Glyph
    let value: String
    let unit: String

    var body: some View {
        VStack(spacing: 2) {
            Overline(text: label, glyph: glyph)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).type(.readoutSmall).foregroundStyle(Palette.ink)
                Text(unit).type(.caption).foregroundStyle(Palette.ink3)
            }
            .fixedSize()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value.replacingOccurrences(of: "\u{2212}", with: "minus ")) \(unit)")
    }
}

/// Lays children out in rows, wrapping when the width runs out.
struct FlowRow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += rowHeight + lineSpacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + lineSpacing; rowHeight = 0 }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Advice, most important first. Each item says what it is based on.
struct AdviceList: View {
    let model: AppModel

    var body: some View {
        if model.advice.isEmpty {
            PanelMessage(glyph: .advice, title: model.isScanning ? "Looking around" : "No advice yet",
                         message: model.isScanning ? "Advice appears after the first scan." : "Scan to see advice for your Wi-Fi.")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s) {
                    ForEach(model.advice) { advice in
                        AdviceCard(advice: advice) {
                            if let band = advice.band { model.chartBand = band }
                            if let first = advice.relatedNetworkIDs.first { model.select(first) }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
    }
}

/// One piece of advice. Warnings carry hazard stripes and a red wash; suggestions and notes a coloured symbol.
struct AdviceCard: View {
    let advice: Advice
    let show: () -> Void

    private var tint: Color {
        switch advice.severity {
        case .warning: Palette.bad
        case .suggestion: Palette.yellow
        case .info: Palette.good
        }
    }

    private var glyph: Glyph {
        switch advice.severity {
        case .warning: .warning
        case .suggestion: .advice
        case .info: .check
        }
    }

    private var isWarning: Bool { advice.severity == .warning }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if isWarning { HazardStripes().frame(height: 10) }
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: glyph.symbolName).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint).accessibilityHidden(true)
                    Text(advice.title).type(.headline).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
                }
                Text(advice.detail).type(.body).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
                Text("Based on: " + advice.basis).type(.caption).foregroundStyle(Palette.ink3).fixedSize(horizontal: false, vertical: true)
                if advice.band != nil || !advice.relatedNetworkIDs.isEmpty {
                    if isWarning {
                        Button("Show on Chart", action: show).buttonStyle(AlertButtonStyle(tint: tint)).padding(.top, 4)
                    } else {
                        Button("Show on Chart", action: show).buttonStyle(PillButtonStyle(compact: true)).padding(.top, 4)
                    }
                }
            }
            .padding(Space.m)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isWarning ? AnyShapeStyle(LinearGradient(colors: [Palette.raised, Color(nsColor: NSColor(hex: 0x3B2022))], startPoint: .top, endPoint: .bottom))
                              : AnyShapeStyle(Palette.raised.opacity(0.75)), in: shape)
        .clipShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(isWarning ? "Warning" : advice.severity == .suggestion ? "Suggestion" : "Note"): \(advice.title). \(advice.detail) Based on: \(advice.basis)")
    }
}
