import SignalwiseCore
import SwiftUI

/// Signal over time for the selected and kept networks, plus the Mac's own connection (dashed). The time
/// axis ends at the latest scan, so nothing redraws between scans. Pointing at the graph reads every line at
/// that moment.
struct SignalGraph: View {
    let series: [(network: NetworkRecord, samples: [SignalHistory.Sample])]
    let connection: [SignalHistory.Sample]
    let end: Date?
    var window: TimeInterval = 300
    /// The pointer's place on the time axis (0 oldest, 1 latest); set directly only for screenshots.
    @State var cursor: Double?

    @Environment(\.textScale) private var textScale

    private static let left: CGFloat = 46
    private static let right: CGFloat = 16

    var body: some View {
        let axisFont = FontCache.font(.axis, scale: textScale)
        let timeFont = FontCache.font(.caption, scale: textScale)
        GeometryReader { proxy in
            let plotWidth = max(10, proxy.size.width - Self.left - Self.right)
            let end = self.end ?? Date()
            let start = end.addingTimeInterval(-window)
            let cursorTime = cursor.map { start.addingTimeInterval($0 * window) }
            Canvas { context, size in
                let bottom: CGFloat = 28 * min(textScale, 1.3)
                let plot = CGRect(x: Self.left, y: 4, width: plotWidth, height: max(10, size.height - bottom - 4))
                func x(_ date: Date) -> CGFloat { plot.minX + CGFloat(date.timeIntervalSince(start) / window) * plot.width }
                func y(_ dbm: Int) -> CGFloat {
                    let clamped = min(max(dbm, -100), -20)
                    return plot.maxY - CGFloat(clamped + 100) / 80 * plot.height
                }

                var grid = Path()
                for dbm in [-80, -60, -40] {
                    grid.move(to: CGPoint(x: plot.minX, y: y(dbm)))
                    grid.addLine(to: CGPoint(x: plot.maxX, y: y(dbm)))
                    let text = context.resolve(Text(Format.dBm(dbm)).font(axisFont).foregroundStyle(Palette.ink3))
                    context.draw(text, at: CGPoint(x: plot.minX - 8, y: y(dbm)), anchor: .trailing)
                }
                for minute in 0...Int(window / 60) {
                    let px = plot.maxX - CGFloat(minute) * plot.width / CGFloat(window / 60)
                    grid.move(to: CGPoint(x: px, y: plot.minY))
                    grid.addLine(to: CGPoint(x: px, y: plot.maxY))
                    let label = minute == 0 ? "Latest scan" : "\(minute) min"
                    let text = context.resolve(Text(label).font(timeFont).foregroundStyle(Palette.ink3))
                    context.draw(text, at: CGPoint(x: px, y: plot.maxY + 5), anchor: minute == 0 ? .topTrailing : .top)
                }
                context.stroke(grid, with: .color(Palette.gridMajor), lineWidth: 1)

                func line(_ samples: [SignalHistory.Sample]) -> Path {
                    var path = Path()
                    for sample in samples where sample.time >= start.addingTimeInterval(-30) {
                        let point = CGPoint(x: x(sample.time), y: y(sample.rssi))
                        if path.isEmpty { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    return path
                }
                func halo(_ point: CGPoint, _ color: Color) {
                    context.fill(Path(ellipseIn: CGRect(x: point.x - 8, y: point.y - 8, width: 16, height: 16)), with: .color(color.opacity(0.22)))
                    context.fill(Path(ellipseIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)), with: .color(color))
                }
                // Up to the cursor the lines keep their colour; after it they turn grey.
                let split = cursorTime.map(x) ?? plot.maxX
                func draw(_ path: Path, _ color: Color, _ style: StrokeStyle) {
                    var before = context
                    before.clip(to: Path(CGRect(x: plot.minX, y: plot.minY - 2, width: split - plot.minX, height: plot.height + 4)))
                    before.stroke(path, with: .color(color), style: style)
                    guard split < plot.maxX else { return }
                    var after = context
                    after.clip(to: Path(CGRect(x: split, y: plot.minY - 2, width: plot.maxX - split, height: plot.height + 4)))
                    after.stroke(path, with: .color(Palette.unlit), style: style)
                }
                if connection.count > 1 {
                    draw(line(connection), Palette.ink2, StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round, dash: [1, 4]))
                }
                for (network, samples) in series {
                    draw(line(samples), Palette.network(network.colorIndex), StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                if cursorTime != nil {
                    var rule = Path()
                    rule.move(to: CGPoint(x: split, y: plot.minY)); rule.addLine(to: CGPoint(x: split, y: plot.maxY))
                    context.stroke(rule, with: .color(Palette.ink2), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                for (network, samples) in series {
                    let sample = cursorTime.map { Self.nearest(samples, to: $0) } ?? samples.last
                    if let sample, sample.time >= start { halo(CGPoint(x: x(sample.time), y: y(sample.rssi)), Palette.network(network.colorIndex)) }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case let .active(point):
                    let position = Double((point.x - Self.left) / plotWidth)
                    cursor = (0...1).contains(position) && hasData ? position : nil
                case .ended: cursor = nil
                }
            }
            .overlay(alignment: .topLeading) {
                if let cursor, let cursorTime {
                    readout(at: cursorTime, end: end)
                        .fixedSize()
                        // Beside the cursor: on its right, over the greyed part, while there is room.
                        .padding(cursor < 0.72 ? .leading : .trailing,
                                 cursor < 0.72 ? Self.left + cursor * plotWidth + 12 : Self.right + (1 - cursor) * plotWidth + 12)
                        .frame(maxWidth: .infinity, alignment: cursor < 0.72 ? .leading : .trailing)
                        .allowsHitTesting(false)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Signal over time")
        .accessibilityValue(accessibilitySummary)
    }

    private var hasData: Bool { !series.isEmpty || connection.count > 1 }

    /// The reading closest to a moment, if there is one within half a minute.
    static func nearest(_ samples: [SignalHistory.Sample], to time: Date) -> SignalHistory.Sample? {
        samples.min { abs($0.time.timeIntervalSince(time)) < abs($1.time.timeIntervalSince(time)) }
            .flatMap { abs($0.time.timeIntervalSince(time)) <= 30 ? $0 : nil }
    }

    private func readout(at time: Date, end: Date) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(Format.time(time)).type(.axis).foregroundStyle(Palette.ink2)
            ForEach(series.prefix(3), id: \.network.id) { network, samples in
                row(network.displayName, Self.nearest(samples, to: time)?.rssi, Palette.network(network.colorIndex))
            }
            if series.count > 3 { Text("+\(series.count - 3) more").type(.caption).foregroundStyle(Palette.ink3) }
            if connection.count > 1 { row("You", Self.nearest(connection, to: time)?.rssi, Palette.ink2) }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Palette.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1))
    }

    private func row(_ name: String, _ rssi: Int?, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(name).type(.caption).foregroundStyle(Palette.ink2).lineLimit(1).frame(maxWidth: 130, alignment: .leading)
            Spacer(minLength: 10)
            Text(Format.dBm(rssi)).type(.axis, weight: .semibold).foregroundStyle(Palette.ink)
        }
    }

    private var accessibilitySummary: String {
        let lines = series.map { item -> String in
            let values = item.samples.suffix(6).map(\.rssi)
            guard let first = values.first, let last = values.last else { return item.network.displayName }
            let trend = last - first > 3 ? "rising" : first - last > 3 ? "falling" : "steady"
            return "\(item.network.displayName): \(Format.dBmUnit(last)), \(trend)"
        }
        return lines.isEmpty ? "No networks selected" : lines.joined(separator: "; ")
    }
}
