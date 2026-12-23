import SignalwiseCore
import SwiftUI

// The data displays. Each is drawn from a value, shows unlit parts in grey so the scale is visible, and is hidden
// from VoiceOver because the view around it speaks the number.

/// Two arcs of dots, lit from the left: the outer one for signal, the inner one for signal above noise.
struct DotArcGauge: View {
    let outer: Double
    let inner: Double
    let color: Color

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width / 2, size.height / 1.2) - 5
            let center = CGPoint(x: size.width / 2, y: radius + 5)
            // Ends inside the canvas, so the glow has no cut edge.
            let reach = min(center.y - radius * 0.35, size.height - center.y + radius * 0.35)
            let glow = CGRect(x: center.x - reach, y: center.y - radius * 0.35 - reach, width: reach * 2, height: reach * 2)
            context.fill(Path(ellipseIn: glow), with: .radialGradient(Gradient(colors: [color.opacity(0.24), color.opacity(0)]),
                                                                    center: CGPoint(x: glow.midX, y: glow.midY), startRadius: 0, endRadius: reach))
            arc(&context, center: center, radius: radius, dots: 25, dot: 7.5, fraction: outer)
            arc(&context, center: center, radius: radius - 15, dots: 21, dot: 7.5, fraction: inner)
        }
        .accessibilityHidden(true)
    }

    private func arc(_ context: inout GraphicsContext, center: CGPoint, radius: CGFloat, dots: Int, dot: CGFloat, fraction: Double) {
        let lit = Int((min(max(fraction, 0), 1) * Double(dots)).rounded())
        for index in 0..<dots {
            // From a little below the left end, over the top, to the same point on the right.
            let angle = Angle.degrees(192 + 156 * Double(index) / Double(dots - 1)).radians
            let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            let rect = CGRect(x: point.x - dot / 2, y: point.y - dot / 2, width: dot, height: dot)
            if index < lit {
                // Brightest at the reading.
                let strength = 0.45 + 0.55 * Double(index + 1) / Double(max(lit, 1))
                context.fill(Path(ellipseIn: rect), with: .color(color.opacity(strength)))
            } else {
                context.fill(Path(ellipseIn: rect), with: .color(Palette.unlit.opacity(0.75)))
            }
        }
    }
}

/// A row of capsules, lit up to the value.
struct CapsuleMeter: View {
    let fraction: Double
    var color: Color = Palette.lime
    var segments = 6
    var height: CGFloat = 4

    var body: some View {
        let lit = fraction <= 0 ? 0 : max(1, Int((min(fraction, 1) * Double(segments)).rounded()))
        HStack(spacing: 2) {
            ForEach(0..<segments, id: \.self) { index in
                Capsule().fill(index < lit ? color : Palette.unlit)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// One bar split into parts, with a legend: how many networks use each kind.
struct ShareBar: View {
    struct Part: Identifiable {
        let name: String
        let count: Int
        let color: Color
        var id: String { name }
    }

    let title: String
    let parts: [Part]

    var body: some View {
        let total = max(1, parts.reduce(0) { $0 + $1.count })
        VStack(alignment: .leading, spacing: Space.s) {
            Overline(text: title)
            GeometryReader { proxy in
                let gap: CGFloat = 3
                let room = proxy.size.width - gap * CGFloat(max(0, parts.count - 1))
                // Every part stays visible, however small its share.
                let smallest: CGFloat = 5
                let spare = room - smallest * CGFloat(parts.count)
                HStack(spacing: gap) {
                    ForEach(parts) { part in
                        Capsule().fill(part.color).frame(width: smallest + max(0, spare) * CGFloat(part.count) / CGFloat(total))
                    }
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
            FlowRow(spacing: 12, lineSpacing: 3) {
                ForEach(parts) { part in
                    HStack(spacing: 5) {
                        Circle().fill(part.color).frame(width: 7, height: 7).accessibilityHidden(true)
                        Text(part.name).type(.caption).foregroundStyle(Palette.ink2)
                        Text("\(part.count)").type(.axis, weight: .medium).foregroundStyle(Palette.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// The load on every 20 MHz channel of a band as columns of dots: one dot per overlapping network, coloured by how
/// much they matter at their signal. The last dot of a full column means "or more".
struct LoadMatrix: View {
    let loads: [ChannelLoad]
    /// Channels to mark under the columns: your own and the recommended one.
    let own: Set<Int>
    let best: Set<Int>
    var rows = 8

    var body: some View {
        Canvas { context, size in
            guard !loads.isEmpty else { return }
            let pitch = size.width / CGFloat(loads.count)
            let markHeight: CGFloat = 8
            let rowPitch = (size.height - markHeight) / CGFloat(rows)
            let cell = CGSize(width: min(pitch - max(1, pitch * 0.2), 13), height: min(rowPitch - 2, 9))
            let peak = max(loads.map(\.networkCount).max() ?? 0, rows)
            for (column, load) in loads.enumerated() {
                let x = pitch * (CGFloat(column) + 0.5)
                let lit = load.networkCount == 0 ? 0 : max(1, Int((Double(load.networkCount) / Double(peak) * Double(rows)).rounded()))
                for row in 0..<rows {
                    let y = size.height - markHeight - rowPitch * (CGFloat(row) + 0.5)
                    let rect = CGRect(x: x - cell.width / 2, y: y - cell.height / 2, width: cell.width, height: cell.height)
                    let color = row < lit ? Palette.load(load.level == .clear ? .light : load.level) : Palette.unlit.opacity(0.6)
                    context.fill(Path(roundedRect: rect, cornerRadius: min(2, cell.width / 3)), with: .color(color))
                }
                if best.contains(load.channel) || own.contains(load.channel) {
                    let mark = CGRect(x: x - min(pitch / 2, cell.width / 2 + 1), y: size.height - 3, width: min(pitch, cell.width + 2), height: 3)
                    context.fill(Path(mark), with: .color(best.contains(load.channel) ? Palette.mint : Palette.ink))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Recent signal readings as floating capsules: each spans from the reading before it to its own.
struct SignalCapsules: View {
    let values: [Int]
    let color: Color
    var slots = 18

    var body: some View {
        Canvas { context, size in
            let recent = Array(values.suffix(slots))
            guard let low = recent.min(), let high = recent.max() else { return }
            // At least 12 dB tall, so a steady signal looks steady.
            let middle = Double(low + high) / 2
            let span = max(Double(high - low), 12)
            let pitch = size.width / CGFloat(slots)
            let width = min(5, pitch - 2)
            let minimum: CGFloat = 12
            func y(_ value: Int) -> CGFloat { (0.5 - CGFloat((Double(value) - middle) / span)) * (size.height - minimum) + minimum / 2 }
            for (index, value) in recent.enumerated() {
                let x = size.width - pitch * (CGFloat(recent.count - index) - 0.5)
                let from = y(index == 0 ? value : recent[index - 1]), to = y(value)
                let top = min(from, to) - minimum / 2, bottom = max(from, to) + minimum / 2
                let rect = CGRect(x: x - width / 2, y: top, width: width, height: bottom - top)
                let strength = 0.3 + 0.7 * (Double(value) - middle + span / 2) / span
                context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(color.opacity(index == recent.count - 1 ? 1 : strength * 0.85)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Diagonal hazard stripes.
struct HazardStripes: View {
    var color: Color = .white.opacity(0.14)

    var body: some View {
        Canvas { context, size in Self.draw(in: CGRect(origin: .zero, size: size), context: context, color: color) }
            .accessibilityHidden(true)
    }

    static func draw(in rect: CGRect, context: GraphicsContext, color: Color, width: CGFloat = 6) {
        var clipped = context
        clipped.clip(to: Path(rect))
        var path = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x + width, y: rect.minY))
            path.addLine(to: CGPoint(x: x + width + rect.height, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.maxY))
            path.closeSubpath()
            x += width * 2
        }
        clipped.fill(path, with: .color(color))
    }
}
