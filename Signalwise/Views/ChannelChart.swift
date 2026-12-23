import SignalwiseCore
import SwiftUI

/// The hero: every network on one band drawn as a shape across the channels it occupies, as tall as its
/// signal, so overlap is obvious. Drawn with Canvas (one pass, no per-network views) to stay smooth with
/// 150 networks.
struct ChannelChart: View {
    let band: Band
    let networks: [NetworkRecord]
    let selection: Set<String>
    let hoveredID: String?
    var onHover: (String?) -> Void = { _ in }
    var onSelect: (String, _ extending: Bool) -> Void = { _, _ in }
    var compact = false
    /// How busy each 20 MHz channel is, drawn as a strip of cells under the plot.
    var loads: [ChannelLoad] = []

    @Environment(\.textScale) private var textScale
    @State private var pointer: CGPoint?

    nonisolated static let floor = -100
    nonisolated static let ceiling = -20

    var body: some View {
        GeometryReader { proxy in
            let geometry = ChartGeometry(band: band, size: proxy.size, compact: compact, textScale: textScale, showsLoads: !loads.isEmpty)
            let ordered = networks.sorted { ($0.rssi, $0.id) < ($1.rssi, $1.id) }
            Canvas(opaque: false, rendersAsynchronously: false) { context, _ in
                drawGrid(&context, geometry)
                drawNetworks(&context, geometry, ordered)
                drawLabels(&context, geometry, ordered)
                drawAxis(&context, geometry)
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case let .active(point):
                    pointer = point
                    onHover(hit(point, geometry, ordered)?.id)
                case .ended:
                    pointer = nil
                    onHover(nil)
                }
            }
            .gesture(SpatialTapGesture().modifiers(.command).onEnded { value in
                if let network = hit(value.location, geometry, ordered) { onSelect(network.id, true) }
            })
            .onTapGesture { point in
                if let network = hit(point, geometry, ordered) { onSelect(network.id, false) }
            }
            .overlay(alignment: .topLeading) {
                if !compact, let pointer, let id = hoveredID, let network = networks.first(where: { $0.id == id }) {
                    HoverReadout(network: network)
                        .fixedSize()
                        .offset(x: min(pointer.x + 14, max(0, proxy.size.width - 260)), y: max(4, pointer.y - 64))
                        .allowsHitTesting(false)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Channel chart, \(band.name)")
        .accessibilityValue(summary)
        .accessibilityChildren {
            ForEach(networks.sorted { $0.placement.primary < $1.placement.primary }) { network in
                Rectangle()
                    .accessibilityLabel(network.displayName)
                    .accessibilityValue("Channel \(network.placement.label), \(network.placement.width.rawValue) megahertz, \(Format.dBmUnit(network.rssi))")
                    .accessibilityAddTraits(selection.contains(network.id) ? [.isSelected, .isButton] : .isButton)
                    .accessibilityAction { onSelect(network.id, false) }
            }
        }
    }

    private var summary: String {
        guard !networks.isEmpty else { return "No networks" }
        let busiest = Dictionary(grouping: networks, by: \.placement.primary).max { $0.value.count < $1.value.count }
        var parts = ["\(networks.count) \(networks.count == 1 ? "network" : "networks")"]
        if let busiest { parts.append("busiest channel \(busiest.key) with \(busiest.value.count)") }
        if let strongest = networks.max(by: { $0.rssi < $1.rssi }) { parts.append("strongest \(strongest.displayName) at \(Format.dBmUnit(strongest.rssi))") }
        return parts.joined(separator: ", ")
    }

    // MARK: Drawing

    private func drawGrid(_ context: inout GraphicsContext, _ g: ChartGeometry) {
        let plot = g.plot
        if band == .ghz5 {
            // Channels 52 to 144 need radar detection (DFS): striped along the top.
            let x0 = g.x(band.frequency(ofChannel: 50)), x1 = g.x(band.frequency(ofChannel: 146))
            let strip = CGRect(x: x0, y: plot.minY, width: x1 - x0, height: compact ? 5 : 16)
            context.fill(Path(CGRect(x: x0, y: plot.minY, width: x1 - x0, height: plot.height)), with: .color(.white.opacity(0.018)))
            HazardStripes.draw(in: strip, context: context, color: .white.opacity(0.09))
            if !compact {
                let label = context.resolve(Text("Radar detection (DFS)").font(g.noteFont).foregroundStyle(Palette.ink2))
                let size = label.measure(in: CGSize(width: strip.width, height: 40))
                context.fill(Path(CGRect(x: strip.midX - size.width / 2 - 6, y: strip.minY, width: size.width + 12, height: strip.height)), with: .color(Palette.panel))
                context.draw(label, at: CGPoint(x: strip.midX, y: strip.midY), anchor: .center)
            }
        }
        var minor = Path()
        var major = Path()
        for channel in g.gridChannels {
            let x = g.x(band.frequency(ofChannel: channel))
            guard x >= plot.minX - 0.5, x <= plot.maxX + 0.5 else { continue }
            if g.labelChannels.contains(channel) {
                major.move(to: CGPoint(x: x, y: plot.minY)); major.addLine(to: CGPoint(x: x, y: plot.maxY))
            } else {
                minor.move(to: CGPoint(x: x, y: plot.minY)); minor.addLine(to: CGPoint(x: x, y: plot.maxY))
            }
        }
        for dbm in stride(from: Self.floor + 20, to: Self.ceiling, by: 20) {
            let y = g.y(dbm)
            major.move(to: CGPoint(x: plot.minX, y: y)); major.addLine(to: CGPoint(x: plot.maxX, y: y))
        }
        context.stroke(minor, with: .color(Palette.gridMinor), lineWidth: 1)
        context.stroke(major, with: .color(Palette.gridMajor), lineWidth: 1)
    }

    /// Bright edges over a fill that fades to nothing at the baseline, so overlap reads as added light.
    private func drawNetworks(_ context: inout GraphicsContext, _ g: ChartGeometry, _ ordered: [NetworkRecord]) {
        let focus = !selection.isEmpty || hoveredID != nil
        func fill(_ path: Path, _ network: NetworkRecord, _ color: Color, _ opacity: Double) {
            context.fill(path, with: .linearGradient(Gradient(colors: [color.opacity(opacity), color.opacity(0)]),
                                                     startPoint: CGPoint(x: 0, y: g.y(network.rssi)), endPoint: CGPoint(x: 0, y: g.plot.maxY)))
        }
        var emphasised: [NetworkRecord] = []
        for network in ordered {
            if selection.contains(network.id) || network.id == hoveredID || (network.isCurrent && !focus) { emphasised.append(network); continue }
            let color = Palette.network(network.colorIndex)
            let path = g.mesa(network)
            let dim = focus ? 0.3 : 1
            fill(path, network, color, 0.2 * dim)
            context.stroke(path, with: .color(color.opacity((network.isCurrent ? 1 : 0.8) * dim)),
                           style: StrokeStyle(lineWidth: network.isCurrent ? 2 : 1.25, lineJoin: .round, dash: network.rssi < -88 ? [3, 3] : []))
        }
        for network in emphasised {
            let color = Palette.network(network.colorIndex)
            let path = g.mesa(network)
            fill(path, network, color, 0.5)
            // A soft glow from two wide faint strokes; a blur filter would cost a layer per network.
            context.stroke(path, with: .color(color.opacity(0.10)), style: StrokeStyle(lineWidth: 12, lineJoin: .round))
            context.stroke(path, with: .color(color.opacity(0.16)), style: StrokeStyle(lineWidth: 6, lineJoin: .round))
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.25, lineJoin: .round))
        }
    }

    private func drawLabels(_ context: inout GraphicsContext, _ g: ChartGeometry, _ ordered: [NetworkRecord]) {
        guard !compact else { return }
        var placed: [CGRect] = []
        let priority = ordered.reversed().sorted { a, b in
            let ka = (selection.contains(a.id) || a.id == hoveredID) ? 2 : a.isCurrent ? 1 : 0
            let kb = (selection.contains(b.id) || b.id == hoveredID) ? 2 : b.isCurrent ? 1 : 0
            return ka != kb ? ka > kb : a.rssi > b.rssi
        }
        let limit = max(4, Int(g.plot.width / 70))
        for network in priority.prefix(40) where placed.count < limit {
            let peak = g.peak(network)
            let name = network.isCurrent ? "\(network.displayName) (you)" : network.displayName
            let text = context.resolve(Text(name).font(g.labelFont).foregroundStyle(Palette.network(network.colorIndex)))
            let size = text.measure(in: CGSize(width: 180, height: 40))
            var rect = CGRect(x: peak.x - size.width / 2, y: peak.y - size.height - 3, width: size.width, height: size.height)
            rect.origin.x = min(max(rect.minX, g.plot.minX + 2), g.plot.maxX - size.width - 2)
            rect.origin.y = max(rect.minY, g.plot.minY + 2)
            let important = selection.contains(network.id) || network.id == hoveredID
            if !important && placed.contains(where: { $0.insetBy(dx: -4, dy: -1).intersects(rect) }) { continue }
            context.fill(Path(roundedRect: rect.insetBy(dx: -3, dy: 0), cornerRadius: 2), with: .color(Palette.panel.opacity(0.85)))
            context.draw(text, in: rect)
            placed.append(rect)
        }
    }

    private func drawAxis(_ context: inout GraphicsContext, _ g: ChartGeometry) {
        let plot = g.plot
        var base = Path()
        base.move(to: CGPoint(x: plot.minX, y: plot.maxY))
        base.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
        context.stroke(base, with: .color(Palette.stroke), lineWidth: 1)
        // The load strip: grey is clear, then green, yellow and red as more and stronger networks overlap.
        for load in loads {
            let center = band.frequency(ofChannel: load.channel)
            let half = (band == .ghz2_4 ? 5.0 : 20.0) / 2
            let x0 = max(g.x(center - half) + 1, plot.minX), x1 = min(g.x(center + half) - 1, plot.maxX)
            guard x1 > x0 else { continue }
            context.fill(Path(roundedRect: CGRect(x: x0, y: plot.maxY + 5, width: x1 - x0, height: 5), cornerRadius: 2), with: .color(Palette.load(load.level)))
        }
        var lastRight = -CGFloat.infinity
        for channel in g.labelChannels {
            let x = g.x(band.frequency(ofChannel: channel))
            guard x >= plot.minX - 1, x <= plot.maxX + 1 else { continue }
            let text = context.resolve(Text("\(channel)").font(g.axisFont).foregroundStyle(Palette.ink2))
            let width = text.measure(in: CGSize(width: 60, height: 20)).width
            guard x - width / 2 > lastRight + 4 else { continue }
            context.draw(text, at: CGPoint(x: x, y: g.axisTop), anchor: .top)
            lastRight = x + width / 2
        }
        if !compact {
            for dbm in stride(from: Self.floor + 20, to: Self.ceiling, by: 20) {
                let text = context.resolve(Text(Format.dBm(dbm)).font(g.axisFont).foregroundStyle(Palette.ink3))
                context.draw(text, at: CGPoint(x: plot.minX - 6, y: g.y(dbm)), anchor: .trailing)
            }
            let unit = context.resolve(Text("dBm").font(g.axisFont).foregroundStyle(Palette.ink3))
            context.draw(unit, at: CGPoint(x: plot.minX - 6, y: plot.minY + 2), anchor: .topTrailing)
        }
    }

    /// The network under a point: of the shapes containing it, the one whose top is nearest above.
    private func hit(_ point: CGPoint, _ g: ChartGeometry, _ ordered: [NetworkRecord]) -> NetworkRecord? {
        guard g.plot.insetBy(dx: -2, dy: -14).contains(point) else { return nil }
        let frequency = g.frequency(atX: point.x)
        let candidates = ordered.filter { frequency >= $0.placement.lowerFrequency && frequency <= $0.placement.upperFrequency }
        let above = candidates.filter { g.y($0.rssi) <= point.y + 6 }
        return above.min { abs(g.y($0.rssi) - point.y) < abs(g.y($1.rssi) - point.y) }
    }
}

/// Maps frequencies and signal levels to points.
struct ChartGeometry {
    let band: Band
    let plot: CGRect
    let span: ClosedRange<Double>
    let labelChannels: [Int]
    let gridChannels: [Int]
    let axisFont: Font
    let labelFont: Font
    let noteFont: Font
    /// Where the channel numbers start.
    let axisTop: CGFloat

    @MainActor
    init(band: Band, size: CGSize, compact: Bool, textScale: CGFloat, showsLoads: Bool = false) {
        self.band = band
        let left: CGFloat = compact ? 6 : 46
        let strip: CGFloat = showsLoads ? 11 : 0
        let bottom: CGFloat = (compact ? 16 : 24 * min(textScale, 1.3)) + strip
        plot = CGRect(x: left, y: compact ? 6 : 4, width: max(10, size.width - left - (compact ? 6 : 16)), height: max(10, size.height - bottom - (compact ? 6 : 4)))
        axisTop = plot.maxY + 4 + strip
        span = band.chartSpan
        axisFont = FontCache.font(.axis, scale: textScale)
        labelFont = FontCache.font(.caption, scale: textScale, weight: .semibold)
        noteFont = FontCache.font(.caption, scale: textScale)
        switch band {
        case .ghz2_4:
            labelChannels = Array(1...14)
            gridChannels = Array(1...14)
        case .ghz5:
            labelChannels = compact ? [36, 100, 149] : [36, 44, 52, 60, 100, 108, 116, 124, 132, 140, 149, 157, 165, 173]
            gridChannels = Array(stride(from: 32, through: 177, by: 4))
        case .ghz6:
            labelChannels = compact ? [1, 97, 193] : Array(stride(from: 1, through: 233, by: 16))
            gridChannels = Array(stride(from: 1, through: 233, by: 8))
        }
    }

    func x(_ frequency: Double) -> CGFloat {
        plot.minX + CGFloat((frequency - span.lowerBound) / (span.upperBound - span.lowerBound)) * plot.width
    }

    func frequency(atX x: CGFloat) -> Double {
        span.lowerBound + Double((x - plot.minX) / plot.width) * (span.upperBound - span.lowerBound)
    }

    func y(_ dbm: Int) -> CGFloat {
        let clamped = min(max(dbm, ChannelChart.floor), ChannelChart.ceiling)
        return plot.maxY - CGFloat(clamped - ChannelChart.floor) / CGFloat(ChannelChart.ceiling - ChannelChart.floor) * plot.height
    }

    func peak(_ network: NetworkRecord) -> CGPoint {
        CGPoint(x: x(network.placement.centerFrequency), y: y(network.rssi))
    }

    /// A flat-topped shape with eased shoulders, from the lower to the upper edge of the occupied spectrum.
    func mesa(_ network: NetworkRecord) -> Path {
        let x0 = x(network.placement.lowerFrequency)
        let x1 = x(network.placement.upperFrequency)
        let top = y(network.rssi)
        let base = plot.maxY
        let shoulder = min((x1 - x0) * 0.22, 14)
        var path = Path()
        path.move(to: CGPoint(x: x0, y: base))
        path.addCurve(to: CGPoint(x: x0 + shoulder, y: top), control1: CGPoint(x: x0 + shoulder * 0.45, y: base), control2: CGPoint(x: x0 + shoulder * 0.4, y: top))
        path.addLine(to: CGPoint(x: x1 - shoulder, y: top))
        path.addCurve(to: CGPoint(x: x1, y: base), control1: CGPoint(x: x1 - shoulder * 0.4, y: top), control2: CGPoint(x: x1 - shoulder * 0.45, y: base))
        return path
    }
}

/// The small readout beside the pointer on the chart.
struct HoverReadout: View {
    let network: NetworkRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Space.xs + 2) {
                Swatch(color: Palette.network(network.colorIndex), size: 9)
                Text(network.displayName).type(.headline).foregroundStyle(Palette.ink)
            }
            Text("Channel \(network.placement.label) · \(network.placement.width.rawValue) MHz · \(Format.dBmUnit(network.rssi))")
                .type(.axis).foregroundStyle(Palette.ink2)
            Text(network.security.name + (network.generation.map { " · \($0.name)" } ?? ""))
                .type(.caption).foregroundStyle(Palette.ink3)
        }
        .padding(.horizontal, Space.s + 2)
        .padding(.vertical, Space.s)
        .background(Palette.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(.white.opacity(0.12), lineWidth: 1))
    }
}
