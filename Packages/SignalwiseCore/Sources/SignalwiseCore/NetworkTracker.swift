import Foundation

/// Keeps every network seen recently, merging each new scan into the last. Networks that drop out of a scan
/// stay listed (with their last-seen time) until `retention` passes. When macOS withholds addresses, networks
/// are matched between scans by band, channel, width and nearest signal.
public struct NetworkTracker: Sendable {
    public var retention: TimeInterval
    public let paletteSize: Int
    /// The most networks kept. Real places stay far below it; a transmitter that invents a new network in every
    /// beacon would otherwise fill the list without end.
    public static let maximumNetworks = 1_000
    public private(set) var records: [String: NetworkRecord] = [:]
    public private(set) var lastScan: Date?
    public private(set) var connection: ConnectionInfo?
    public private(set) var namesRevealed = true
    private var anonymousCounter = 0

    public init(retention: TimeInterval = 300, paletteSize: Int = 12) {
        self.retention = retention
        self.paletteSize = paletteSize
    }

    /// Networks sorted strongest first.
    public var networks: [NetworkRecord] {
        records.values.sorted { ($0.rssi, $1.id) > ($1.rssi, $0.id) }
    }

    public mutating func reset() {
        records = [:]
        lastScan = nil
        connection = nil
        anonymousCounter = 0
    }

    /// Updates only the connection (from a link-quality event between scans).
    public mutating func update(connection: ConnectionInfo?) {
        self.connection = connection
        for key in records.keys {
            let wasCurrent = records[key]!.isCurrent
            let isCurrent = Self.matches(records[key]!, connection)
            if wasCurrent != isCurrent { records[key]!.isCurrent = isCurrent }
        }
    }

    /// Merges a scan. Returns the IDs of networks seen in this scan.
    @discardableResult
    public mutating func ingest(_ frame: ScanFrame, at date: Date, registry: OUIRegistry) -> Set<String> {
        connection = frame.connection
        namesRevealed = frame.namesRevealed
        lastScan = date
        var seen = Set<String>()

        // Named observations: keyed by address.
        var anonymous: [Sighting] = []
        for observation in frame.observations {
            guard let bssid = observation.bssid?.lowercased(), !bssid.isEmpty else {
                anonymous.append(observation)
                continue
            }
            // The same address can appear twice in one scan (a dual-band radio reporting both); keep the stronger.
            if seen.contains(bssid), let existing = records[bssid], existing.lastSeen == date, existing.rssi >= observation.rssi {
                continue
            }
            records[bssid] = NetworkRecord.make(
                id: bssid, observation: observation, at: date, namesRevealed: frame.namesRevealed,
                connection: frame.connection, registry: registry, previous: records[bssid], paletteSize: paletteSize
            )
            seen.insert(bssid)
        }

        // Anonymous observations: match to anonymous records in the same slot by nearest signal.
        let groups = Dictionary(grouping: anonymous) { SlotKey(band: $0.band, channel: $0.channel, width: $0.width) }
        for (slot, observations) in groups {
            var candidates = records.values.filter { $0.address == nil && SlotKey($0.observation) == slot && !seen.contains($0.id) }
            for observation in observations.sorted(by: { $0.rssi > $1.rssi }) {
                let match = candidates.min { abs($0.rssi - observation.rssi) < abs($1.rssi - observation.rssi) }
                let id: String
                if let match, abs(match.rssi - observation.rssi) <= 15 {
                    id = match.id
                    candidates.removeAll { $0.id == match.id }
                } else {
                    anonymousCounter += 1
                    id = "anon-\(slot.band.rawValue)-\(slot.channel)-\(anonymousCounter)"
                }
                records[id] = NetworkRecord.make(
                    id: id, observation: observation, at: date, namesRevealed: frame.namesRevealed,
                    connection: frame.connection, registry: registry, previous: records[id], paletteSize: paletteSize
                )
                seen.insert(id)
            }
        }

        // Forget networks not seen for longer than the retention, and refresh "current".
        for (id, record) in records {
            if !seen.contains(id) {
                if date.timeIntervalSince(record.lastSeen) > retention {
                    records[id] = nil
                } else {
                    records[id]!.isCurrent = Self.matches(record, frame.connection)
                }
            }
        }
        // Without addresses, mark the strongest network on the connected channel as current.
        if let connection = frame.connection, connection.isAssociated, connection.bssid == nil,
           let placement = connection.placement {
            let best = records.values
                .filter { seen.contains($0.id) && $0.band == placement.band && $0.placement.primary == placement.primary }
                .min { abs($0.rssi - connection.rssi) < abs($1.rssi - connection.rssi) }
            if let best {
                for id in records.keys where records[id]!.isCurrent { records[id]!.isCurrent = false }
                records[best.id]!.isCurrent = true
            }
        }
        // Over the limit, networks known the longest stay, so made-up ones can't push out the real ones.
        if records.count > Self.maximumNetworks {
            let kept = records.values.sorted {
                if $0.isCurrent != $1.isCurrent { return $0.isCurrent }
                if $0.firstSeen != $1.firstSeen { return $0.firstSeen < $1.firstSeen }
                return ($0.rssi, $1.id) > ($1.rssi, $0.id)
            }.prefix(Self.maximumNetworks)
            records = Dictionary(uniqueKeysWithValues: kept.map { ($0.id, $0) })
            seen.formIntersection(records.keys)
        }
        return seen
    }

    private static func matches(_ record: NetworkRecord, _ connection: ConnectionInfo?) -> Bool {
        guard let connection, connection.isAssociated, let bssid = connection.bssid, let address = record.address else {
            return record.isCurrent && connection?.isAssociated == true && connection?.bssid == nil
        }
        return bssid.lowercased() == address.lowercased()
    }

    private struct SlotKey: Hashable {
        var band: Band
        var channel: Int
        var width: ChannelWidth

        init(band: Band, channel: Int, width: ChannelWidth) {
            self.band = band
            self.channel = channel
            self.width = width
        }

        init(_ observation: Sighting) {
            self.init(band: observation.band, channel: observation.channel, width: observation.width)
        }
    }
}
