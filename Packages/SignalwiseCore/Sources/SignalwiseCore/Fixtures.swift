import Foundation

/// A recorded scan session: one or more frames replayed in order. Used for tests, screenshots and the Debug
/// fixture mode. Never holds anything but Wi-Fi scan results.
public struct FixtureFile: Codable, Sendable {
    public static let currentFormat = 1

    public var format: Int
    public var name: String
    public var summary: String
    /// Where the data came from: "Recorded on a Mac" or "Synthesised to the 802.11 specification".
    public var source: String
    public var recordedAt: Date
    public var frames: [ScanFrame]

    public init(name: String, summary: String, source: String, recordedAt: Date, frames: [ScanFrame]) {
        format = Self.currentFormat
        self.name = name
        self.summary = summary
        self.source = source
        self.recordedAt = recordedAt
        self.frames = frames
    }

    public enum LoadError: Error, LocalizedError, Equatable {
        case newerFormat(Int)
        case empty

        public var errorDescription: String? {
            switch self {
            case let .newerFormat(format): "This recording uses format \(format), made by a newer Signalwise. Update Signalwise to open it."
            case .empty: "This recording has no scans."
            }
        }
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    /// Loads a recording, refusing (not modifying) one from a newer format.
    public static func load(_ data: Data) throws -> FixtureFile {
        struct Header: Decodable { var format: Int }
        let header = try decoder().decode(Header.self, from: data)
        guard header.format <= currentFormat else { throw LoadError.newerFormat(header.format) }
        let file = try decoder().decode(FixtureFile.self, from: data)
        guard !file.frames.isEmpty else { throw LoadError.empty }
        return file
    }

    public func encoded() throws -> Data { try Self.encoder().encode(self) }
}

/// A small deterministic random number generator (SplitMix64), so fixtures are the same on every run.
public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// Builds the bundled fixtures. Deterministic: the same seed always gives the same bytes.
public enum FixtureFactory {
    /// Real IEEE prefixes for the makers that appear in the fixtures.
    static let vendors: [(prefix: String, ssidStyle: String)] = [
        ("34:F7:16", "TP-Link_"), ("54:A7:03", "TP-Link_"), ("40:5D:82", "NETGEAR"), ("DC:EF:09", "NETGEAR"),
        ("F0:EE:7A", ""), ("00:26:18", "ASUS_"), ("04:92:26", "ASUS_"), ("F0:9F:C2", ""), ("80:2A:A8", ""),
        ("08:F0:1E", "eero"), ("98:ED:7E", "eero"), ("60:70:6C", ""), ("34:2B:70", "ARRIS-"), ("E0:06:30", "HUAWEI-"),
        ("74:12:13", "Linksys"), ("9C:E3:30", ""), ("D4:24:DD", "FRITZ!Box 7590 "), ("98:9B:CB", "FRITZ!Box 7530 "),
        ("58:1D:D8", "Livebox-"), ("1C:E4:DD", ""), ("CC:EB:5E", "Xiaomi_"), ("64:4E:D7", "DIRECT-"),
        ("D4:BD:4F", ""), ("78:28:CA", "Sonos_"), ("84:28:59", ""), ("F8:0D:A9", "Zyxel_"), ("BC:22:28", "dlink-"),
        ("60:1B:52", "Vodafone-"), ("00:80:77", "DIRECT-"),
    ]

    static let homeNames = [
        "Corner Flat", "Hollis 4B", "The Burrow", "Marlow House", "Apt 12", "Kestrel", "Fig Tree", "Ivy Court 3",
        "Second Floor", "Studio North", "Pine & Oak", "Willow Lane", "Harbour View", "Laundry Room", "Bluebell",
        "Nest", "Attic", "Garden Flat", "Meadow 21", "Rooftop", "Oriel", "Cobalt", "Juniper", "Quince", "Lantern",
        "Café Moka", "Bakery Guest", "Yoga Studio", "Dentist Guest", "Bike Shop", "Flat 7", "Tamarind", "Copperfield",
        "Hearth", "Clover", "Linden 5", "Orchard", "Basil", "Sorrel", "Larkspur", "Wren", "Heron", "Saffron",
        "Wohnung 3", "Maison Blanche", "Casa Lua", "Kotiverkko", "Övre plan", "Ναυτίλος", "ひかり", "Quarry",
    ]

    /// The 150-network apartment block across three bands, 12 scans ten seconds apart.
    public static func apartment(frames frameCount: Int = 12) -> FixtureFile {
        var rng = SeededGenerator(seed: 0x5167_6E61_6C77_6973)
        var specs: [Spec] = []
        var nameIndex = 0
        func nextName(_ rng: inout SeededGenerator, vendor: (prefix: String, ssidStyle: String)) -> String {
            if !vendor.ssidStyle.isEmpty && Int.random(in: 0..<3, using: &rng) == 0 {
                let suffix = String(format: "%04X", Int.random(in: 0..<0xFFFF, using: &rng))
                switch vendor.ssidStyle {
                case "DIRECT-": return "DIRECT-\(suffix.prefix(2))-Printer"
                case "NETGEAR", "eero", "Linksys": return vendor.ssidStyle + String(Int.random(in: 10..<99, using: &rng))
                default: return vendor.ssidStyle + suffix
                }
            }
            defer { nameIndex += 1 }
            let suffixes = ["", " Upstairs", " Annex", " Loft", " Back"]
            return homeNames[nameIndex % homeNames.count] + suffixes[(nameIndex / homeNames.count) % suffixes.count]
        }

        // Your own network: dual band plus 6 GHz, on a crowded 2.4 GHz channel at 40 MHz.
        let own = "Corner Flat"
        nameIndex = 1
        let ownVendor = "08:F0:1E"
        specs.append(Spec(ssid: own, bssid: ownVendor + ":4A:21:10", placement: .init(band: .ghz2_4, primary: 6, width: .mhz40),
                          rssi: -77, generation: .wifi6, streams: 2, security: .wpa2Personal, k: true, r: true, v: true, stations: 9))
        specs.append(Spec(ssid: own, bssid: ownVendor + ":4A:21:11", placement: .init(band: .ghz5, primary: 36, width: .mhz80),
                          rssi: -64, generation: .wifi6, streams: 2, security: .wpa2Personal, k: true, r: true, v: true, stations: 4))
        specs.append(Spec(ssid: own, bssid: ownVendor + ":4A:21:12", placement: .init(band: .ghz6, primary: 37, width: .mhz160),
                          rssi: -69, generation: .wifi6E, streams: 2, security: .wpa3Personal, k: true, r: true, v: true, stations: 1))

        // 2.4 GHz: 67 more, mostly on 1, 6 and 11, some on the in-between channels, some at 40 MHz.
        let channels24 = [1, 1, 1, 6, 6, 6, 6, 11, 11, 11, 11, 3, 4, 8, 9, 2, 13, 5, 10]
        for i in 0..<67 {
            let vendor = vendors[Int.random(in: 0..<vendors.count, using: &rng)]
            let primary = channels24[Int.random(in: 0..<channels24.count, using: &rng)]
            let width: ChannelWidth = Int.random(in: 0..<6, using: &rng) == 0 ? .mhz40 : .mhz20
            let generation: WiFiGeneration = [.wifi4, .wifi4, .wifi5, .wifi6, .wifi6, .legacy][Int.random(in: 0..<6, using: &rng)]
            let security: SecurityKind = pick([.wpa2Personal, .wpa2Personal, .wpa2Personal, .wpa2WPA3Personal, .wpa2Personal, .wpaWpa2, .open, .wep, .wpa3Personal, .wpa2Enterprise], &rng)
            let hidden = i % 17 == 5
            let randomized = i % 13 == 7
            specs.append(Spec(
                ssid: hidden ? nil : nextName(&rng, vendor: vendor),
                bssid: address(vendor.prefix, randomized: randomized, &rng),
                placement: .init(band: .ghz2_4, primary: primary, width: width),
                rssi: Int.random(in: -93 ... -52, using: &rng), generation: generation == .wifi5 ? .wifi4 : generation,
                streams: Int.random(in: 1...3, using: &rng), security: security,
                k: Bool.random(using: &rng), r: Int.random(in: 0..<4, using: &rng) == 0, v: Bool.random(using: &rng),
                stations: Int.random(in: 0...14, using: &rng), wps: Int.random(in: 0..<3, using: &rng) == 0
            ))
        }

        // 5 GHz: 60, across UNII-1, DFS and UNII-3, widths 20 to 160.
        let blocks5: [(Int, ChannelWidth)] = [
            (36, .mhz80), (40, .mhz80), (44, .mhz80), (48, .mhz80), (36, .mhz40), (44, .mhz20), (149, .mhz80), (153, .mhz80),
            (157, .mhz80), (161, .mhz80), (149, .mhz40), (165, .mhz20), (52, .mhz80), (60, .mhz40), (100, .mhz80),
            (104, .mhz160), (116, .mhz80), (132, .mhz40), (36, .mhz160), (149, .mhz20), (40, .mhz20), (157, .mhz40),
        ]
        for i in 0..<60 {
            let vendor = vendors[Int.random(in: 0..<vendors.count, using: &rng)]
            let (primary, width) = blocks5[Int.random(in: 0..<blocks5.count, using: &rng)]
            let generation: WiFiGeneration = pick([.wifi5, .wifi5, .wifi6, .wifi6, .wifi6, .wifi7, .wifi4], &rng)
            let security: SecurityKind = pick([.wpa2Personal, .wpa2Personal, .wpa2WPA3Personal, .wpa3Personal, .wpa2Enterprise, .wpa2Personal, .owe], &rng)
            specs.append(Spec(
                ssid: i % 19 == 4 ? nil : nextName(&rng, vendor: vendor) + (Int.random(in: 0..<4, using: &rng) == 0 ? "-5G" : ""),
                bssid: address(vendor.prefix, randomized: i % 11 == 3, &rng),
                placement: .init(band: .ghz5, primary: primary, width: generation == .wifi4 ? min(width, .mhz40) : width),
                rssi: Int.random(in: -92 ... -55, using: &rng), generation: generation,
                streams: Int.random(in: 2...4, using: &rng), security: security,
                k: Bool.random(using: &rng), r: Int.random(in: 0..<3, using: &rng) == 0, v: Bool.random(using: &rng),
                stations: Int.random(in: 0...20, using: &rng)
            ))
        }

        // 6 GHz: 20, wide channels, WPA3 or Enhanced Open only.
        let blocks6: [(Int, ChannelWidth)] = [(5, .mhz80), (21, .mhz80), (37, .mhz160), (53, .mhz80), (69, .mhz160), (101, .mhz320),
                                              (133, .mhz160), (165, .mhz80), (197, .mhz320), (5, .mhz160), (85, .mhz80)]
        for i in 0..<20 {
            let vendor = vendors[Int.random(in: 0..<vendors.count, using: &rng)]
            let (primary, width) = blocks6[Int.random(in: 0..<blocks6.count, using: &rng)]
            let generation: WiFiGeneration = width == .mhz320 || Int.random(in: 0..<3, using: &rng) == 0 ? .wifi7 : .wifi6E
            specs.append(Spec(
                ssid: i == 9 ? nil : nextName(&rng, vendor: vendor) + (Bool.random(using: &rng) ? "-6G" : ""),
                bssid: address(vendor.prefix, randomized: i % 7 == 2, &rng),
                placement: .init(band: .ghz6, primary: primary, width: width),
                rssi: Int.random(in: -90 ... -60, using: &rng), generation: generation,
                streams: Int.random(in: 2...4, using: &rng), security: Int.random(in: 0..<5, using: &rng) == 0 ? .owe : .wpa3Personal,
                k: true, r: Bool.random(using: &rng), v: true, stations: Int.random(in: 0...6, using: &rng)
            ))
        }

        let connection = ConnectionInfo(
            interfaceName: "en0", isPoweredOn: true, isAssociated: true, ssid: own, bssid: specs[0].bssid,
            rssi: -77, noise: -90, transmitRate: 144, band: .ghz2_4, channel: 6, width: .mhz40, security: .wpa2Personal,
            generation: .wifi6, countryCode: "US", supportsSixGHz: true
        )
        let frames = makeFrames(specs, connection: connection, count: frameCount, dropouts: true, rng: &rng)
        return FixtureFile(
            name: "Apartment block",
            summary: "150 networks across 2.4, 5 and 6 GHz in a busy building. You're on a crowded 2.4 GHz channel at 40 MHz with WPA2; your router also offers 5 and 6 GHz.",
            source: "Synthesised to the 802.11 specification (beacons encoded byte for byte) with real IEEE maker prefixes.",
            recordedAt: Date(timeIntervalSince1970: 1_794_585_600), frames: frames
        )
    }

    /// A quiet detached house: few neighbours, you're on a clean 5 GHz channel with WPA3 close to the router.
    public static func quietHouse(frames frameCount: Int = 12) -> FixtureFile {
        var rng = SeededGenerator(seed: 0x7175_6965_7468_6F75)
        let own = "Lindenhof"
        var specs: [Spec] = [
            Spec(ssid: own, bssid: "D4:24:DD:31:7E:40", placement: .init(band: .ghz5, primary: 149, width: .mhz80), rssi: -47,
                 generation: .wifi6, streams: 4, security: .wpa3Personal, k: true, r: true, v: true, stations: 6),
            Spec(ssid: own, bssid: "D4:24:DD:31:7E:41", placement: .init(band: .ghz2_4, primary: 1, width: .mhz20), rssi: -44,
                 generation: .wifi6, streams: 2, security: .wpa2WPA3Personal, k: true, r: true, v: true, stations: 3),
            Spec(ssid: "Gartenhaus", bssid: "98:9B:CB:02:11:9A", placement: .init(band: .ghz2_4, primary: 11, width: .mhz20), rssi: -83,
                 generation: .wifi4, streams: 2, security: .wpa2Personal, k: false, r: false, v: false, stations: 1),
            Spec(ssid: "Nachbarn", bssid: "34:F7:16:5C:88:02", placement: .init(band: .ghz2_4, primary: 11, width: .mhz20), rssi: -87,
                 generation: .wifi5, streams: 2, security: .wpa2Personal, k: false, r: false, v: true, stations: 2),
            Spec(ssid: "Nachbarn", bssid: "34:F7:16:5C:88:03", placement: .init(band: .ghz5, primary: 36, width: .mhz80), rssi: -89,
                 generation: .wifi5, streams: 2, security: .wpa2Personal, k: false, r: false, v: true, stations: 0),
            Spec(ssid: "DIRECT-7A-Printer", bssid: "00:80:77:9E:12:6A", placement: .init(band: .ghz2_4, primary: 6, width: .mhz20), rssi: -79,
                 generation: .wifi4, streams: 1, security: .wpa2Personal, k: false, r: false, v: false, stations: 0, wps: true),
            Spec(ssid: nil, bssid: "D4:24:DD:31:7E:42", placement: .init(band: .ghz5, primary: 149, width: .mhz80), rssi: -48,
                 generation: .wifi6, streams: 4, security: .wpa3Personal, k: true, r: false, v: true, stations: 1),
            Spec(ssid: "Sonos_Q1", bssid: "78:28:CA:44:10:01", placement: .init(band: .ghz5, primary: 157, width: .mhz20), rssi: -66,
                 generation: .wifi5, streams: 1, security: .wpa2Personal, k: false, r: false, v: false, stations: 0),
            Spec(ssid: "Weber 6G", bssid: "F0:9F:C2:7A:00:15", placement: .init(band: .ghz6, primary: 37, width: .mhz160), rssi: -88,
                 generation: .wifi7, streams: 2, security: .wpa3Personal, k: true, r: true, v: true, stations: 0),
        ]
        specs[0].countryCode = "DE"
        for index in specs.indices { specs[index].countryCode = "DE" }
        let connection = ConnectionInfo(
            interfaceName: "en0", isPoweredOn: true, isAssociated: true, ssid: own, bssid: specs[0].bssid,
            rssi: -47, noise: -95, transmitRate: 1201, band: .ghz5, channel: 149, width: .mhz80, security: .wpa3Personal,
            generation: .wifi6, countryCode: "DE", supportsSixGHz: true
        )
        let frames = makeFrames(specs, connection: connection, count: frameCount, dropouts: false, rng: &rng)
        return FixtureFile(
            name: "Quiet house",
            summary: "Nine networks around a detached house. You're on a clean 5 GHz channel with WPA3, close to the router.",
            source: "Synthesised to the 802.11 specification (beacons encoded byte for byte) with real IEEE maker prefixes.",
            recordedAt: Date(timeIntervalSince1970: 1_794_589_200), frames: frames
        )
    }

    /// The apartment as macOS shows it without Location permission: no names, addresses, noise or beacons.
    public static func namesHidden() -> FixtureFile {
        var file = apartment(frames: 6)
        file.name = "Apartment block, Location off"
        file.summary = "The apartment block as macOS reports it without Location permission: channels and signal only."
        file.frames = file.frames.map(stripNames)
        return file
    }

    /// Removes what macOS withholds without Location permission.
    public static func stripNames(_ frame: ScanFrame) -> ScanFrame {
        var frame = frame
        frame.namesRevealed = false
        frame.connection?.ssid = nil
        frame.connection?.bssid = nil
        frame.observations = frame.observations.map { observation in
            var observation = observation
            observation.ssid = nil
            observation.bssid = nil
            observation.noise = nil
            observation.informationElements = nil
            observation.countryCode = nil
            return observation
        }
        return frame
    }

    // MARK: Building blocks

    struct Spec {
        var ssid: String?
        var bssid: String
        var placement: ChannelPlacement
        var rssi: Int
        var generation: WiFiGeneration
        var streams: Int
        var security: SecurityKind
        var k: Bool
        var r: Bool
        var v: Bool
        var stations: Int
        var wps = false
        var countryCode = "US"
    }

    static func pick<T>(_ options: [T], _ rng: inout SeededGenerator) -> T {
        options[Int.random(in: 0..<options.count, using: &rng)]
    }

    static func address(_ prefix: String, randomized: Bool, _ rng: inout SeededGenerator) -> String {
        var bytes = prefix.split(separator: ":").compactMap { UInt8($0, radix: 16) }
        if randomized {
            // A locally administered address (bit 1 of the first byte), as mesh and guest radios often use.
            bytes[0] = (bytes[0] | 0x02) & 0xFE
        }
        for _ in 0..<3 { bytes.append(UInt8.random(in: 0...255, using: &rng)) }
        return bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
    }

    static func observation(_ spec: Spec, rssi: Int, noise: Int) -> Sighting {
        var options = BeaconBuilder.Options(ssid: spec.ssid, placement: spec.placement, generation: spec.generation,
                                            streams: spec.streams, security: spec.security, countryCode: spec.countryCode)
        options.radioMeasurement = spec.k
        options.fastTransition = spec.r
        options.bssTransition = spec.v
        options.stations = spec.stations
        options.utilization = min(0.9, Double(spec.stations) * 0.04 + 0.05)
        options.wps = spec.wps
        options.bssColor = Int(spec.bssid.utf8.reduce(0) { ($0 &+ Int($1)) % 63 }) + 1
        let hints: [SecurityKind]? = spec.security == .wep ? [.wep] : nil
        return Sighting(
            ssid: spec.ssid, bssid: spec.bssid, rssi: rssi, noise: noise, band: spec.placement.band,
            channel: spec.placement.primary, width: spec.placement.width, beaconInterval: 100, countryCode: spec.countryCode,
            informationElements: BeaconBuilder.beacon(options), securityHints: hints, generationHints: nil
        )
    }

    static func makeFrames(_ specs: [Spec], connection: ConnectionInfo, count: Int, dropouts: Bool, rng: inout SeededGenerator) -> [ScanFrame] {
        var drift = [Int](repeating: 0, count: specs.count)
        var frames: [ScanFrame] = []
        for frameIndex in 0..<count {
            var observations: [Sighting] = []
            for (index, spec) in specs.enumerated() {
                drift[index] = max(-6, min(6, drift[index] + Int.random(in: -2...2, using: &rng)))
                let rssi = max(-95, min(-30, spec.rssi + drift[index]))
                // Faint networks miss some scans, as they do on the air.
                if dropouts && rssi < -88 && Int.random(in: 0..<3, using: &rng) == 0 { continue }
                let noise = spec.placement.band == .ghz2_4 ? -90 + Int.random(in: -2...1, using: &rng) : -95 + Int.random(in: -2...2, using: &rng)
                observations.append(observation(spec, rssi: rssi, noise: noise))
            }
            var frameConnection = connection
            frameConnection.rssi = connection.rssi + drift[0] / 2
            frames.append(ScanFrame(offset: Double(frameIndex) * 10, connection: frameConnection, observations: observations, namesRevealed: true))
        }
        return frames
    }
}
