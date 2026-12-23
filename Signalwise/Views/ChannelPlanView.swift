import SignalwiseCore
import SwiftUI

/// The inspector's Channels tab: how busy each channel of the chart's band is, the best channels for a router, and
/// what the networks around you use.
struct ChannelPlanView: View {
    let model: AppModel

    var body: some View {
        if let plan = model.plans[model.chartBand], !model.allNetworks.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    headline(plan)
                    matrix(plan)
                    ranking(plan)
                    Rule()
                    ShareBar(title: "Security", parts: security)
                    if !generations.isEmpty { ShareBar(title: "Wi-Fi generation", parts: generations) }
                }
                .padding(.horizontal, Metrics.tilePadding)
                .padding(.top, 2)
                .padding(.bottom, Metrics.tilePadding)
            }
        } else {
            PanelMessage(glyph: .channels, title: model.isScanning ? "Looking around" : "No channels yet",
                         message: "Channel loads appear after a scan.")
        }
    }

    private func headline(_ plan: BandPlan) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            if let best = plan.ranking.first {
                figure("Quietest on \(plan.band.name)", "\(best.placement.primary)", best.placement.width.name, Palette.mint)
            }
            Spacer(minLength: 0)
            if let own = plan.own {
                figure("Yours", "\(own.placement.primary)", plan.ownIsGood ? "Good choice" : own.networkCount == 1 ? "1 overlap" : "\(own.networkCount) overlaps",
                       plan.ownIsGood ? Palette.mint : Palette.ink)
            }
        }
    }

    private func figure(_ title: String, _ value: String, _ note: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Overline(text: title)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).type(.hero).foregroundStyle(tint)
                Text(note).type(.caption).foregroundStyle(Palette.ink2)
            }
            .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    private func matrix(_ plan: BandPlan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LoadMatrix(loads: plan.loads, own: marked(plan.own), best: marked(plan.ranking.first))
                .frame(height: 92)
            HStack(spacing: 0) {
                Text("\(plan.loads.first?.channel ?? 0)").type(.axis)
                Spacer()
                Text("Channel").type(.caption)
                Spacer()
                Text("\(plan.loads.last?.channel ?? 0)").type(.axis)
            }
            .foregroundStyle(Palette.ink3)
            FlowRow(spacing: 12, lineSpacing: 3) {
                ForEach([ChannelLoad.Level.light, .busy, .crowded], id: \.self) { level in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2).fill(Palette.load(level)).frame(width: 7, height: 7)
                        Text(level.name.capitalized).type(.caption).foregroundStyle(Palette.ink2)
                    }
                }
            }
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Load per channel on \(plan.band.name)")
        .accessibilityValue(plan.loads.filter { $0.networkCount > 0 }.map { "\($0.channel) \($0.level.name), \($0.networkCount) networks" }.joined(separator: "; "))
    }

    /// The channels a placement covers; on 2.4 GHz, where channels overlap, just its own number.
    private func marked(_ score: ChannelScore?) -> Set<Int> {
        guard let placement = score?.placement else { return [] }
        return placement.band == .ghz2_4 ? [placement.primary] : Set(placement.coveredChannels)
    }

    private func ranking(_ plan: BandPlan) -> some View {
        let top = Array(plan.ranking.prefix(5))
        let worst = max(plan.ranking.last?.score ?? 0, 0.01)
        return VStack(alignment: .leading, spacing: 0) {
            Overline(text: "Least crowded first, \((top.first?.placement.width ?? plan.width).name)").padding(.bottom, 4)
            ForEach(Array(top.enumerated()), id: \.element) { index, score in
                if index > 0 { Rule() }
                HStack(spacing: Space.s) {
                    Text("\(score.placement.primary)").type(.value, weight: .semibold).foregroundStyle(index == 0 ? Palette.mint : Palette.ink)
                        .frame(width: 30, alignment: .leading)
                    CapsuleMeter(fraction: score.networkCount == 0 ? 0 : score.score / worst, color: Palette.load(max(.light, loadLevel(score))))
                        .frame(width: 92)
                    if score.isDFS { Text("DFS").type(.overline).foregroundStyle(Palette.ink3).help("Needs radar detection") }
                    Spacer(minLength: 0)
                    Text(score.networkCount == 0 ? "Clear" : score.networkCount == 1 ? "1 network" : "\(score.networkCount) networks").type(.caption).foregroundStyle(Palette.ink2)
                }
                .frame(height: 28)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Channel \(score.placement.primary)\(score.isDFS ? ", needs radar detection" : "")")
                .accessibilityValue("\(score.networkCount) overlapping networks")
            }
        }
    }

    private func loadLevel(_ score: ChannelScore) -> ChannelLoad.Level { .init(score: score.score) }

    private var security: [ShareBar.Part] {
        let networks = model.allNetworks
        func part(_ name: String, _ color: Color, _ matches: (SecurityKind) -> Bool) -> ShareBar.Part {
            .init(name: name, count: networks.filter { matches($0.security) }.count, color: color)
        }
        return [
            part("WPA3", Palette.mint) { $0.name.hasPrefix("WPA3") },
            part("WPA2", Palette.cyan) { !$0.isWeak && $0 != .unknown && !$0.name.hasPrefix("WPA3") },
            part("Weak or open", Palette.bad) { $0.isWeak },
            part("Unknown", Palette.unlit) { $0 == .unknown },
        ].filter { $0.count > 0 }
    }

    private var generations: [ShareBar.Part] {
        let known = model.allNetworks.compactMap(\.generation)
        let colors: [WiFiGeneration: Color] = [.wifi7: Palette.purple, .wifi6E: Palette.network(5), .wifi6: Palette.cyan, .wifi5: Palette.lime, .wifi4: Palette.yellow]
        return WiFiGeneration.allCases.sorted(by: >).compactMap { generation in
            let count = known.filter { $0 == generation }.count
            return count == 0 ? nil : .init(name: generation.name, count: count, color: colors[generation] ?? Palette.ink3)
        }
    }
}
