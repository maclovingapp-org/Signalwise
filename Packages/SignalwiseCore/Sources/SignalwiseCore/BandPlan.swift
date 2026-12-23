import Foundation

/// How busy one 20 MHz channel is right now.
public struct ChannelLoad: Sendable, Hashable, Identifiable {
    public enum Level: Int, Sendable, Comparable, CaseIterable {
        case clear = 0, light, busy, crowded

        public init(score: Double) {
            switch score {
            case ..<0.05: self = .clear
            case ..<1.5: self = .light
            case ..<4: self = .busy
            default: self = .crowded
            }
        }

        public var name: String {
            switch self {
            case .clear: "clear"
            case .light: "light"
            case .busy: "busy"
            case .crowded: "crowded"
            }
        }

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var channel: Int
    /// Overlap weighted by signal, as in `ChannelScore`.
    public var score: Double
    public var networkCount: Int
    public var isDFS: Bool

    public var id: Int { channel }
    public var level: Level { Level(score: score) }
}

/// Where to put a router on one band: the load on every 20 MHz channel and the channels to choose from, least
/// crowded first. It uses the same scores and the same idea of "your own network" as the advice, so the two agree.
public struct BandPlan: Sendable, Hashable {
    public var band: Band
    /// The channel width the ranking is for: your connection's on its band, else the usual one.
    public var width: ChannelWidth
    public var loads: [ChannelLoad]
    public var ranking: [ChannelScore]
    /// Your own channel, when you're connected on this band.
    public var own: ChannelScore?

    /// Your channel is about as quiet as the quietest one, so there's no reason to move (the advice's rule).
    public var ownIsGood: Bool {
        guard let own, let best = ranking.first else { return false }
        return Advisor.isGoodChoice(own, best: best)
    }

    public init(band: Band, networks: [NetworkRecord], connection: ConnectionInfo?) {
        self.band = band
        let ownIDs = Advisor.ownNetworkIDs(networks: networks, connection: connection)
        width = Advisor.planningWidth(band: band, networks: networks, connection: connection)
        let onBand = networks.filter { $0.band == band }
        loads = band.axisChannels.map { channel in
            let score = Advisor.score(ChannelPlacement(band: band, primary: channel, width: .mhz20), networks: onBand, excludedIDs: ownIDs)
            return ChannelLoad(channel: channel, score: score.score, networkCount: score.networkCount, isDFS: score.isDFS)
        }
        ranking = Advisor.ranking(band: band, width: width, networks: onBand, excludedIDs: ownIDs)
        if connection?.isAssociated == true, connection?.band == band,
           let placement = networks.first(where: \.isCurrent)?.placement ?? connection?.placement {
            own = Advisor.score(placement, networks: onBand, excludedIDs: ownIDs)
        }
    }
}
