import Foundation

/// One piece of advice, with what it is based on.
public struct Advice: Identifiable, Sendable, Hashable {
    public enum Kind: String, Sendable {
        case channel, band, security, distance, width, connection
    }

    public enum Severity: Int, Sendable, Comparable {
        case info = 0, suggestion, warning
        public static func < (lhs: Severity, rhs: Severity) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var id: String
    public var kind: Kind
    public var severity: Severity
    public var title: String
    public var detail: String
    /// What the advice is based on, in one sentence.
    public var basis: String
    public var band: Band?
    public var recommendedChannel: Int?
    public var relatedNetworkIDs: [String]

    public init(id: String, kind: Kind, severity: Severity, title: String, detail: String, basis: String,
                band: Band? = nil, recommendedChannel: Int? = nil, relatedNetworkIDs: [String] = []) {
        self.id = id
        self.kind = kind
        self.severity = severity
        self.title = title
        self.detail = detail
        self.basis = basis
        self.band = band
        self.recommendedChannel = recommendedChannel
        self.relatedNetworkIDs = relatedNetworkIDs
    }
}

/// How crowded one candidate channel is.
public struct ChannelScore: Sendable, Hashable {
    public var placement: ChannelPlacement
    /// Overlap weighted by signal: a strong network fully on the channel counts about 1.
    public var score: Double
    /// Networks that overlap it at all (and are strong enough to matter).
    public var networkCount: Int
    public var isDFS: Bool
}

public enum Advisor {
    /// How much a network on the same spectrum matters, by its signal: -60 dBm or stronger counts fully,
    /// -92 dBm and below not at all.
    public static func weight(rssi: Int) -> Double {
        min(1.25, max(0, Double(rssi + 92) / 32))
    }

    /// Candidate channels for a band at a width, as routers offer them.
    public static func candidates(band: Band, width: ChannelWidth) -> [ChannelPlacement] {
        switch band {
        case .ghz2_4:
            return [1, 6, 11].map { ChannelPlacement(band: band, primary: $0, width: .mhz20) }
        case .ghz5:
            let primaries: [Int]
            switch width {
            case .mhz20: primaries = [36, 40, 44, 48, 52, 56, 60, 64, 100, 104, 108, 112, 116, 120, 124, 128, 132, 136, 140, 144, 149, 153, 157, 161, 165]
            case .mhz40: primaries = [36, 44, 52, 60, 100, 108, 116, 124, 132, 140, 149, 157]
            case .mhz80: primaries = [36, 52, 100, 116, 132, 149]
            case .mhz160, .mhz320: primaries = [36, 100]
            }
            let w = min(width, .mhz160)
            return primaries.map { ChannelPlacement(band: band, primary: $0, width: w) }
        case .ghz6:
            let step = max(4, width.subchannels * 4)
            // Primary on the preferred scanning channel (5, 21, 37…) inside each block.
            return stride(from: 1, through: 233 - (width.subchannels - 1) * 4, by: step).map { start in
                let psc = stride(from: start, to: start + step, by: 4).first { ($0 - 5) % 16 == 0 } ?? start
                return ChannelPlacement(band: band, primary: psc, width: width)
            }
        }
    }

    /// Scores a placement against the networks around it (excluding `excludedIDs`, usually your own).
    public static func score(_ placement: ChannelPlacement, networks: [NetworkRecord], excludedIDs: Set<String>) -> ChannelScore {
        var score = 0.0
        var count = 0
        for network in networks where network.band == placement.band && !excludedIDs.contains(network.id) {
            let fraction = network.placement.overlapFraction(with: placement)
            guard fraction > 0 else { continue }
            let weight = weight(rssi: network.rssi)
            guard weight > 0 else { continue }
            score += weight * fraction
            count += 1
        }
        return ChannelScore(placement: placement, score: score, networkCount: count, isDFS: placement.band.isDFS(channel: placement.primary))
    }

    /// Every candidate for a band, least crowded first.
    public static func ranking(band: Band, width: ChannelWidth, networks: [NetworkRecord], excludedIDs: Set<String>) -> [ChannelScore] {
        candidates(band: band, width: width)
            .map { score($0, networks: networks, excludedIDs: excludedIDs) }
            .sorted { ($0.score, $0.isDFS ? 1 : 0, $0.placement.primary) < ($1.score, $1.isDFS ? 1 : 0, $1.placement.primary) }
    }

    /// Your own access points: the connected one and anything else broadcasting the same name.
    static func ownNetworkIDs(networks: [NetworkRecord], connection: ConnectionInfo?) -> Set<String> {
        let current = networks.first { $0.isCurrent }
        var ownIDs = Set(networks.filter(\.isCurrent).map(\.id))
        if let ownName = connection?.ssid ?? current?.name {
            ownIDs.formUnion(networks.filter { $0.name == ownName }.map(\.id))
        }
        // Other radios of the same access point (guest or hidden networks) differ only in the last byte.
        if let base = current?.address.flatMap(Self.radioPrefix) {
            ownIDs.formUnion(networks.filter { $0.address.flatMap(Self.radioPrefix) == base }.map(\.id))
        }
        return ownIDs
    }

    /// Whether your channel is close enough to the quietest one that moving wouldn't help noticeably.
    static func isGoodChoice(_ own: ChannelScore, best: ChannelScore) -> Bool {
        best.placement.coveredChannels.contains(own.placement.primary) || own.score - best.score < 0.6 || own.score <= best.score * 1.5
    }

    /// The channel width to plan for: your connection's on its own band, else 20 MHz on 2.4 GHz and 80 MHz above.
    static func planningWidth(band: Band, networks: [NetworkRecord], connection: ConnectionInfo?) -> ChannelWidth {
        if connection?.isAssociated == true, connection?.band == band,
           let width = connection?.width ?? networks.first(where: \.isCurrent)?.placement.width { return width }
        return band == .ghz2_4 ? .mhz20 : .mhz80
    }

    /// All advice for the current state, most important first.
    public static func advice(
        networks: [NetworkRecord], connection: ConnectionInfo?, history: SignalHistory, now: Date
    ) -> [Advice] {
        var list: [Advice] = []
        let current = networks.first { $0.isCurrent }
        let connected = connection?.isAssociated == true
        let ownName = connection?.ssid ?? current?.name
        let ownIDs = ownNetworkIDs(networks: networks, connection: connection)

        // Channel per band.
        let bands = Band.allCases.filter { band in networks.contains { $0.band == band } || connection?.band == band }
        for band in bands {
            let isOwnBand = connected && connection?.band == band
            let width = planningWidth(band: band, networks: networks, connection: connection)
            let ranking = ranking(band: band, width: width, networks: networks, excludedIDs: ownIDs)
            guard let best = ranking.first else { continue }
            let othersOnBand = networks.filter { $0.band == band && !ownIDs.contains($0.id) }.count
            let basis = "Overlap with \(othersOnBand) other \(othersOnBand == 1 ? "network" : "networks") on \(band.name) in the latest scan, weighted by signal strength\(ownIDs.isEmpty ? "" : "; your own network is left out")."
            let bestLabel = "channel \(best.placement.primary)\(width > .mhz20 ? " (\(width.name))" : "")"
            if isOwnBand, let ownPlacement = current?.placement ?? connection?.placement {
                let mine = score(ownPlacement, networks: networks, excludedIDs: ownIDs)
                if isGoodChoice(mine, best: best) {
                    list.append(Advice(
                        id: "channel-\(band.rawValue)", kind: .channel, severity: .info,
                        title: "Channel \(ownPlacement.primary) is a good choice",
                        detail: mine.networkCount == 0
                            ? "No other network overlaps your channel on \(band.name)."
                            : "\(mine.networkCount) other \(mine.networkCount == 1 ? "network overlaps" : "networks overlap") it, fewer or weaker than on the other channels.",
                        basis: basis, band: band, recommendedChannel: ownPlacement.primary
                    ))
                } else {
                    var detail = "Your network shares channel \(ownPlacement.primary) with \(mine.networkCount) \(mine.networkCount == 1 ? "network" : "networks"). Set your router to \(bestLabel), where \(best.networkCount == 0 ? "nothing else overlaps" : "\(best.networkCount) weaker or fewer networks overlap")."
                    if best.isDFS, let safe = ranking.first(where: { !$0.isDFS }) {
                        detail += " Channels 52 to 144 need radar detection; if your router drops off now and then, use channel \(safe.placement.primary) instead."
                    }
                    list.append(Advice(
                        id: "channel-\(band.rawValue)", kind: .channel, severity: .suggestion,
                        title: "Move to channel \(best.placement.primary) on \(band.name)",
                        detail: detail, basis: basis, band: band, recommendedChannel: best.placement.primary,
                        relatedNetworkIDs: networks.filter { $0.placement.overlaps(ownPlacement) && !ownIDs.contains($0.id) }.map(\.id)
                    ))
                }
            } else {
                var detail = best.networkCount == 0
                    ? "Nothing overlaps \(bestLabel). Use it if you set up a router on \(band.name)."
                    : "\(bestLabel.prefix(1).uppercased() + bestLabel.dropFirst()) has the least overlap here. Use it if you set up a router on \(band.name)."
                if best.isDFS, let safe = ranking.first(where: { !$0.isDFS }) {
                    detail += " It needs radar detection (DFS); channel \(safe.placement.primary) is the quietest without."
                }
                list.append(Advice(
                    id: "channel-\(band.rawValue)", kind: .channel, severity: .info,
                    title: "Quietest on \(band.name): channel \(best.placement.primary)",
                    detail: detail, basis: basis, band: band, recommendedChannel: best.placement.primary
                ))
            }
        }

        guard let connection, connection.isAssociated else {
            if connection?.isPoweredOn == false {
                list.insert(Advice(id: "connection", kind: .connection, severity: .info, title: "Wi-Fi is off",
                                   detail: "Turn on Wi-Fi to see the networks around you and your own connection.",
                                   basis: "Reported by macOS for this Mac's Wi-Fi interface."), at: 0)
            } else if connection != nil {
                list.insert(Advice(id: "connection", kind: .connection, severity: .info, title: "Not connected",
                                   detail: "This Mac isn't on a Wi-Fi network, so there's no connection to check. The channel advice is for setting up a router.",
                                   basis: "Reported by macOS for this Mac's Wi-Fi interface."), at: 0)
            }
            return sorted(list)
        }

        // Band.
        if let band = connection.band {
            let sameName = networks.filter { ownName != nil && $0.name == ownName && !$0.isCurrent }
            if band == .ghz2_4 {
                if let better = sameName.filter({ $0.band != .ghz2_4 && $0.rssi >= -75 && ($0.band != .ghz6 || connection.supportsSixGHz) })
                    .max(by: { ($0.band, $0.rssi) < ($1.band, $1.rssi) }) {
                    list.append(Advice(
                        id: "band", kind: .band, severity: .suggestion,
                        title: "Use the \(better.band.name) band",
                        detail: "Your router also broadcasts on \(better.band.name), at \(better.rssi) dBm here. It has more room and less interference than 2.4 GHz, which mainly helps at a distance. Turn on band steering, or give each band its own name and join \(better.band.name).",
                        basis: "\"\(ownName ?? "")\" seen on \(better.band.name) at \(better.rssi) dBm in the latest scan.",
                        band: better.band, relatedNetworkIDs: [better.id]
                    ))
                } else {
                    let own = current?.placement ?? connection.placement
                    let crowd = own.map { placement in networks.filter { $0.placement.overlaps(placement) && !ownIDs.contains($0.id) && weight(rssi: $0.rssi) > 0.3 }.count } ?? 0
                    if crowd >= 4 {
                        list.append(Advice(
                            id: "band", kind: .band, severity: .suggestion,
                            title: "Consider moving to 5 GHz",
                            detail: "2.4 GHz is crowded here: \(crowd) networks overlap your channel. If your router has a 5 GHz band, turn it on and join it; it has far more channels.",
                            basis: "\(crowd) networks stronger than -82 dBm overlap your channel; no 5 GHz network with your name was seen.",
                            band: .ghz5
                        ))
                    }
                }
            } else if band == .ghz5, connection.supportsSixGHz,
                      let six = sameName.filter({ $0.band == .ghz6 && $0.rssi >= -70 }).max(by: { $0.rssi < $1.rssi }) {
                list.append(Advice(
                    id: "band", kind: .band, severity: .suggestion,
                    title: "Use the 6 GHz band",
                    detail: "Your router also broadcasts on 6 GHz at \(six.rssi) dBm here, and this Mac supports it. 6 GHz is the least crowded band, though it reaches less far.",
                    basis: "\"\(ownName ?? "")\" seen on 6 GHz at \(six.rssi) dBm in the latest scan.",
                    band: .ghz6, relatedNetworkIDs: [six.id]
                ))
            }
        }

        // Width on a crowded 2.4 GHz band.
        if connection.band == .ghz2_4, let own = current?.placement ?? connection.placement, own.width >= .mhz40 {
            let overlapping = networks.filter { $0.placement.overlaps(own) && !ownIDs.contains($0.id) && weight(rssi: $0.rssi) > 0 }
            if overlapping.count >= 3 {
                list.append(Advice(
                    id: "width", kind: .width, severity: .suggestion,
                    title: "Use 20 MHz on 2.4 GHz",
                    detail: "Your network uses 40 MHz, which covers most of the 2.4 GHz band and overlaps \(overlapping.count) neighbours. At 20 MHz it shares less and usually gets steadier speeds.",
                    basis: "Channel width \(own.width.name) from your router's beacon; \(overlapping.count) overlapping networks in the latest scan.",
                    band: .ghz2_4, relatedNetworkIDs: overlapping.map(\.id)
                ))
            }
        }

        // Security.
        let security = current?.security ?? connection.security ?? .unknown
        let securitySource = current?.beacon != nil
            ? "The security your router advertises in its beacon for \"\(ownName ?? "your network")\": \(current?.beacon?.rsn?.akmSuites.map(\.name).joined(separator: ", ") ?? security.name)."
            : "Security reported by macOS for this connection: \(security.name)."
        switch security {
        case .open:
            list.append(Advice(id: "security", kind: .security, severity: .warning, title: "Your network has no password",
                               detail: "Anyone nearby can join it and see unencrypted traffic. Turn on WPA2/WPA3 or WPA3 in your router's settings.",
                               basis: securitySource))
        case .wep, .wpa, .wpaWpa2:
            list.append(Advice(id: "security", kind: .security, severity: .warning, title: "Upgrade your network's security",
                               detail: "\(security.name) can be broken quickly. Choose WPA2/WPA3 (or WPA3 if all your devices support it) in your router's settings.",
                               basis: securitySource))
        case .wpa2Personal:
            list.append(Advice(id: "security", kind: .security, severity: .suggestion, title: "Turn on WPA3 if your router offers it",
                               detail: "WPA2 is still sound, but WPA3 protects the password against guessing. WPA2/WPA3 mode keeps older devices connected.",
                               basis: securitySource))
        default:
            break
        }

        // Distance.
        let average = history.connectionAverage(over: 60, now: now)
        let rssi = average?.rssi ?? Double(connection.rssi)
        let noise = average?.noise ?? (connection.noise < 0 ? Double(connection.noise) : nil)
        let snr = noise.map { rssi - $0 }
        let readings = average?.count ?? 1
        let reading = "Average of \(readings) \(readings == 1 ? "reading" : "readings") from the last minute: signal \(Int(rssi.rounded())) dBm\(noise.map { ", noise \(Int($0.rounded())) dBm" } ?? "")."
        if rssi < -75 || (snr ?? 99) < 18 {
            list.append(Advice(id: "distance", kind: .distance, severity: .warning, title: "Your access point is too far away",
                               detail: "The signal is weak\(snr.map { " (\(Int($0.rounded())) dB above the noise)" } ?? ""), so speeds drop and calls may break up. Move closer, lift the router off the floor and away from metal, or add a mesh point between you.",
                               basis: reading))
        } else if rssi < -67 || (snr ?? 99) < 25 {
            list.append(Advice(id: "distance", kind: .distance, severity: .suggestion, title: "The signal is on the weak side",
                               detail: "Fine for browsing, but video calls and big downloads would be steadier closer to the access point or with one less wall in between.",
                               basis: reading))
        }

        return sorted(list)
    }

    /// An address without its last byte and without the locally administered bit, to group one access point's radios.
    static func radioPrefix(_ address: String) -> String? {
        guard var bytes = OUIRegistry.bytes(of: address) else { return nil }
        bytes[0] &= ~0x02
        return bytes.dropLast().map { String(format: "%02x", $0) }.joined()
    }

    private static func sorted(_ list: [Advice]) -> [Advice] {
        let order: [Advice.Kind] = [.connection, .distance, .security, .band, .channel, .width]
        return list.sorted {
            if $0.severity != $1.severity { return $0.severity > $1.severity }
            let a = order.firstIndex(of: $0.kind) ?? 0
            let b = order.firstIndex(of: $1.kind) ?? 0
            if a != b { return a < b }
            return ($0.band ?? .ghz2_4) < ($1.band ?? .ghz2_4)
        }
    }
}

/// A plain-language verdict on the connection.
public struct ConnectionVerdict: Sendable, Hashable {
    public enum Grade: Int, Sendable, Comparable {
        case off = 0, disconnected, poor, fair, good, excellent
        public static func < (lhs: Grade, rhs: Grade) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var grade: Grade
    public var headline: String
    public var explanation: String

    public init(connection: ConnectionInfo?, crowdedChannel: Bool = false, weakSecurity: Bool = false) {
        guard let connection, connection.isPoweredOn else {
            self.init(grade: .off, headline: "Wi-Fi is off", explanation: "Turn on Wi-Fi to see your connection.")
            return
        }
        guard connection.isAssociated else {
            self.init(grade: .disconnected, headline: "Not connected", explanation: "This Mac isn't on a Wi-Fi network. The networks around you are still listed.")
            return
        }
        let snr = connection.snr ?? (connection.rssi + 92)
        let grade: Grade
        var sentence: String
        if connection.rssi >= -55 && snr >= 35 {
            grade = .excellent
            sentence = "Strong signal with plenty of room above the noise."
        } else if connection.rssi >= -67 && snr >= 25 {
            grade = .good
            sentence = "Reliable for video calls and streaming."
        } else if connection.rssi >= -75 && snr >= 15 {
            grade = .fair
            sentence = "Usable, but distance or walls cost speed. Moving closer helps."
        } else {
            grade = .poor
            sentence = "Expect drop-outs and slow pages: the access point is too far away or blocked."
        }
        if crowdedChannel { sentence += " Your channel is crowded." }
        if weakSecurity { sentence += " Its security is out of date." }
        let headline: String = switch grade {
        case .excellent: "Excellent"
        case .good: "Good"
        case .fair: "Fair"
        case .poor: "Poor"
        case .disconnected: "Not connected"
        case .off: "Wi-Fi is off"
        }
        self.init(grade: grade, headline: headline, explanation: sentence)
    }

    public init(grade: Grade, headline: String, explanation: String) {
        self.grade = grade
        self.headline = headline
        self.explanation = explanation
    }
}
