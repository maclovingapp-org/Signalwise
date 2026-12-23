import Foundation

/// The three Wi-Fi bands a Mac can see.
public enum Band: String, Codable, CaseIterable, Sendable, Comparable, Hashable {
    case ghz2_4 = "2.4"
    case ghz5 = "5"
    case ghz6 = "6"

    public var name: String { "\(rawValue) GHz" }

    private var order: Int {
        switch self {
        case .ghz2_4: 0
        case .ghz5: 1
        case .ghz6: 2
        }
    }

    public static func < (lhs: Band, rhs: Band) -> Bool { lhs.order < rhs.order }

    /// Centre frequency in MHz of a 20 MHz channel number in this band.
    public func frequency(ofChannel channel: Int) -> Double {
        switch self {
        case .ghz2_4: channel == 14 ? 2484 : 2407 + 5 * Double(channel)
        case .ghz5: 5000 + 5 * Double(channel)
        case .ghz6: channel == 2 ? 5935 : 5950 + 5 * Double(channel)
        }
    }

    /// The channel nearest to a frequency (inverse of `frequency(ofChannel:)`).
    public func channel(atFrequency mhz: Double) -> Double {
        switch self {
        case .ghz2_4: mhz >= 2484 ? 14 : (mhz - 2407) / 5
        case .ghz5: (mhz - 5000) / 5
        case .ghz6: (mhz - 5950) / 5
        }
    }

    /// The frequency span the channel chart shows for this band, in MHz.
    public var chartSpan: ClosedRange<Double> {
        switch self {
        case .ghz2_4: 2400...2495
        case .ghz5: 5150...5895
        case .ghz6: 5925...7125
        }
    }

    /// The 20 MHz channels drawn as ticks on the chart's axis.
    public var axisChannels: [Int] {
        switch self {
        case .ghz2_4: Array(1...14)
        case .ghz5: [36, 40, 44, 48, 52, 56, 60, 64, 100, 104, 108, 112, 116, 120, 124, 128, 132, 136, 140, 144, 149, 153, 157, 161, 165, 169, 173, 177]
        case .ghz6: Array(stride(from: 1, through: 233, by: 4))
        }
    }

    /// Channels that need radar detection (DFS) before an access point may use them.
    public func isDFS(channel: Int) -> Bool {
        self == .ghz5 && (52...144).contains(channel)
    }
}

/// An operating channel width.
public enum ChannelWidth: Int, Codable, CaseIterable, Sendable, Comparable {
    case mhz20 = 20
    case mhz40 = 40
    case mhz80 = 80
    case mhz160 = 160
    case mhz320 = 320

    public var megahertz: Double { Double(rawValue) }
    public var name: String { "\(rawValue) MHz" }
    /// How many 20 MHz channels it covers.
    public var subchannels: Int { rawValue / 20 }

    public static func < (lhs: ChannelWidth, rhs: ChannelWidth) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Where a network sits in its band: its primary 20 MHz channel, its width and the centre of the whole
/// channel. The chart draws the span from `lowerFrequency` to `upperFrequency`.
public struct ChannelPlacement: Codable, Sendable, Hashable {
    public var band: Band
    public var primary: Int
    public var width: ChannelWidth
    /// The channel number at the centre of the occupied span (the "centre channel" or CCFS).
    public var center: Int

    public init(band: Band, primary: Int, width: ChannelWidth, center: Int) {
        self.band = band
        self.primary = primary
        self.width = width
        self.center = center
    }

    /// A placement from the primary channel and width alone, using the standard channel plan. Used when the
    /// beacon (and with it the exact centre) is not available.
    public init(band: Band, primary: Int, width: ChannelWidth) {
        self.init(band: band, primary: primary, width: width,
                  center: ChannelPlacement.standardCenter(band: band, primary: primary, width: width))
    }

    public var centerFrequency: Double { band.frequency(ofChannel: center) }
    public var primaryFrequency: Double { band.frequency(ofChannel: primary) }

    /// 2.4 GHz transmissions spread over 22 MHz (DSSS) or 20 MHz (OFDM); drawing 22 MHz keeps the familiar
    /// overlap of channels 1, 6 and 11 honest.
    private var spreadMHz: Double {
        band == .ghz2_4 && width == .mhz20 ? 22 : width.megahertz
    }

    public var lowerFrequency: Double { centerFrequency - spreadMHz / 2 }
    public var upperFrequency: Double { centerFrequency + spreadMHz / 2 }

    /// The 20 MHz channels this placement covers.
    public var coveredChannels: [Int] {
        let first = center - 2 * (width.subchannels - 1)
        return (0..<width.subchannels).map { first + 4 * $0 }
    }

    /// Whether two placements share any spectrum (on the same band).
    public func overlaps(_ other: ChannelPlacement) -> Bool {
        band == other.band && lowerFrequency < other.upperFrequency && other.lowerFrequency < upperFrequency
    }

    /// How much of `other`'s spectrum this one covers, 0 to 1.
    public func overlapFraction(with other: ChannelPlacement) -> Double {
        guard band == other.band else { return 0 }
        let low = max(lowerFrequency, other.lowerFrequency)
        let high = min(upperFrequency, other.upperFrequency)
        guard high > low else { return 0 }
        return (high - low) / (other.upperFrequency - other.lowerFrequency)
    }

    /// The text people know: "36" or "36 (+42)".
    public var label: String {
        width == .mhz20 || center == primary ? "\(primary)" : "\(primary), centre \(center)"
    }

    /// The centre channel for a primary channel under the usual channel plan.
    public static func standardCenter(band: Band, primary: Int, width: ChannelWidth) -> Int {
        switch band {
        case .ghz2_4:
            guard width == .mhz40 else { return primary }
            // Without the HT Operation element we can't know the secondary channel; most routers put it above
            // on the low channels and below on the high ones.
            return primary <= 7 ? primary + 2 : primary - 2
        case .ghz5:
            let blocks: [(ClosedRange<Int>, Int)]
            switch width {
            case .mhz20: return primary
            case .mhz40:
                blocks = [(36...40, 38), (44...48, 46), (52...56, 54), (60...64, 62), (100...104, 102), (108...112, 110),
                          (116...120, 118), (124...128, 126), (132...136, 134), (140...144, 142), (149...153, 151),
                          (157...161, 159), (165...169, 167), (173...177, 175)]
            case .mhz80:
                blocks = [(36...48, 42), (52...64, 58), (100...112, 106), (116...128, 122), (132...144, 138),
                          (149...161, 155), (165...177, 171)]
            case .mhz160, .mhz320:
                blocks = [(36...64, 50), (100...128, 114), (149...177, 163)]
            }
            return blocks.first { $0.0.contains(primary) }?.1 ?? primary
        case .ghz6:
            guard primary >= 1 else { return primary }
            switch width {
            case .mhz20: return primary
            case .mhz40: return ((primary - 1) / 8) * 8 + 3
            case .mhz80: return ((primary - 1) / 16) * 16 + 7
            case .mhz160: return ((primary - 1) / 32) * 32 + 15
            case .mhz320: return ((primary - 1) / 64) * 64 + 31
            }
        }
    }
}
