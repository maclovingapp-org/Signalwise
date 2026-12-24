import Foundation

/// A network as Signalwise shows it: the latest observation, decoded and tracked over time.
public struct NetworkRecord: Identifiable, Sendable, Hashable {
    /// The access point address in lower case, or a stable "anon-…" ID when macOS withholds addresses.
    public let id: String
    public var observation: Sighting
    public var beacon: BeaconInfo?
    public var placement: ChannelPlacement
    public var maker: String?
    public var isRandomizedAddress: Bool
    public var security: SecurityKind
    public var generation: WiFiGeneration?
    public var maxRate: Double?
    public var firstSeen: Date
    public var lastSeen: Date
    /// Index into the app's network palette; stable for an ID, so a network keeps its colour everywhere.
    public var colorIndex: Int
    /// The Mac is connected to this access point.
    public var isCurrent: Bool
    /// Whether macOS revealed names when this network was last seen.
    public var namesRevealed: Bool

    public var name: String? { observation.ssid ?? beacon?.ssid }
    public var address: String? { observation.bssid }
    public var band: Band { placement.band }
    public var rssi: Int { observation.rssi }
    public var noise: Int? { observation.noise }
    public var snr: Int? { noise.map { rssi - $0 } }

    /// The network hides its name in its beacons.
    public var isHidden: Bool {
        if let beacon { return beacon.isHidden && observation.ssid == nil }
        return namesRevealed && observation.ssid == nil
    }

    /// What to call the network in the table and chart.
    public var displayName: String {
        if let name, !name.isEmpty { return Self.printable(name) }
        if isHidden { return "Hidden network" }
        return namesRevealed ? "No name" : "Name hidden"
    }

    /// A name as one line of plain text. Line breaks, control characters and the marks that reverse text are
    /// shown as "\u{FFFD}", so a name can't pass for something else or break the layout.
    static func printable(_ name: String) -> String {
        func isUnsafe(_ scalar: Unicode.Scalar) -> Bool {
            switch scalar.value {
            case 0x202A...0x202E, 0x2066...0x2069, 0x2028, 0x2029: true
            default: scalar.properties.generalCategory == .control
            }
        }
        guard name.unicodeScalars.contains(where: isUnsafe) else { return name }
        var result = String.UnicodeScalarView()
        for scalar in name.unicodeScalars { result.append(isUnsafe(scalar) ? "\u{FFFD}" : scalar) }
        return String(result)
    }

    public var signalQuality: SignalQuality { SignalQuality(rssi: rssi) }

    /// Seconds since this network was last seen, relative to `now`.
    public func age(at now: Date) -> TimeInterval { now.timeIntervalSince(lastSeen) }

    /// The text summary VoiceOver reads for a row.
    public var accessibilitySummary: String {
        var parts = [displayName, "\(band.name) channel \(placement.primary)", "\(placement.width.rawValue) megahertz",
                     "signal \(rssi) dBm, \(signalQuality.name)", security.name]
        if let generation { parts.append(generation.name) }
        if isCurrent { parts.insert("connected", at: 1) }
        return parts.joined(separator: ", ")
    }
}

/// Plain-language signal bands, by received signal strength.
public enum SignalQuality: Int, Sendable, Comparable, CaseIterable {
    case none = 0, faint, weak, fair, good, excellent

    public init(rssi: Int) {
        switch rssi {
        case ..<(-90): self = .none
        case ..<(-80): self = .faint
        case ..<(-70): self = .weak
        case ..<(-60): self = .fair
        case ..<(-50): self = .good
        default: self = .excellent
        }
    }

    public var name: String {
        switch self {
        case .none: "barely there"
        case .faint: "faint"
        case .weak: "weak"
        case .fair: "fair"
        case .good: "good"
        case .excellent: "excellent"
        }
    }

    public static func < (lhs: SignalQuality, rhs: SignalQuality) -> Bool { lhs.rawValue < rhs.rawValue }
}

extension NetworkRecord {
    /// Builds a record from an observation. `previous` carries first-seen time and colour forward.
    static func make(
        id: String, observation: Sighting, at date: Date, namesRevealed: Bool, connection: ConnectionInfo?,
        registry: OUIRegistry, previous: NetworkRecord?, paletteSize: Int
    ) -> NetworkRecord {
        let beacon = observation.informationElements.map(BeaconInfo.decode)
        let width = beacon?.operatingWidth.map { max($0, observation.width) } ?? observation.width
        var placement = ChannelPlacement(band: observation.band, primary: observation.channel, width: width)
        if let beacon, let center = beacon.centerChannel, beacon.operatingWidth == width {
            placement.center = center
        }
        let privacy: Bool? = observation.securityHints.map { $0.contains(.wep) ? true : ($0 == [.open] ? false : nil) } ?? nil
        let security: SecurityKind
        if let beacon {
            security = SecurityKind.from(rsn: beacon.rsn, wpa: beacon.wpa, oweTransition: beacon.oweTransition, privacy: privacy)
        } else if let hints = observation.securityHints, let best = hints.max() {
            security = best
        } else {
            security = .unknown
        }
        let generation = beacon?.generation(on: observation.band) ?? observation.generationHints?.max().map {
            $0 == .wifi6 && observation.band == .ghz6 ? .wifi6E : $0
        }
        let address = observation.bssid
        let isCurrent: Bool = {
            guard let connection, connection.isAssociated else { return false }
            if let bssid = connection.bssid, let address { return bssid.lowercased() == address.lowercased() }
            return false
        }()
        return NetworkRecord(
            id: id,
            observation: observation,
            beacon: beacon,
            placement: placement,
            maker: address.flatMap { registry.maker(for: $0) },
            isRandomizedAddress: address.map(OUIRegistry.isRandomized) ?? false,
            security: security,
            generation: generation,
            maxRate: beacon?.maxRate(on: observation.band, width: width),
            firstSeen: previous?.firstSeen ?? date,
            lastSeen: date,
            colorIndex: previous?.colorIndex ?? Self.colorIndex(for: id, paletteSize: paletteSize),
            isCurrent: isCurrent,
            namesRevealed: namesRevealed
        )
    }

    /// FNV-1a, so a network gets the same colour on every launch (Swift's `hashValue` is seeded per process).
    public static func colorIndex(for id: String, paletteSize: Int) -> Int {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in id.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x100000001b3
        }
        return Int(hash % UInt64(max(paletteSize, 1)))
    }
}
