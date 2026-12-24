import Foundation
import Testing
@testable import SignalwiseCore

/// Anyone within radio range decides what these parsers read.
@Suite("Hostile input and stress", .timeLimit(.minutes(1)))
struct HostileInputTests {
    struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 29)
        }
    }

    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    func records(_ sightings: [Sighting], connection: ConnectionInfo? = nil) -> [NetworkRecord] {
        var tracker = NetworkTracker()
        tracker.ingest(ScanFrame(connection: connection, observations: sightings, namesRevealed: true), at: Self.start, registry: OUIRegistry(lines: ""))
        return tracker.networks
    }

    func sighting(_ name: String?, bssid: String? = "a4:2b:b0:00:00:01", rssi: Int = -50) -> Sighting {
        Sighting(ssid: name, bssid: bssid, rssi: rssi, noise: -95, band: .ghz5, channel: 36, width: .mhz80)
    }

    @Test("A network name can't add rows or formulas to an export", arguments: [
        "x\r\n=HYPERLINK(\"http://example.com\")", "x\n=1+1", "x\r=1+1", "\r\n=1+1", "=1+1", "+1+1", "-1+1", "@SUM(1)", "\t=1+1", "=\u{301}1+1",
    ])
    func csvInjection(name: String) throws {
        let csv = CSVExport.csv(for: records([sighting(name)]))
        // Read it back the way a spreadsheet does: a line break counts only outside quotes.
        var rows: [[String]] = [[""]]
        var quoted = false
        for scalar in csv.unicodeScalars {
            switch scalar {
            case "\"": quoted.toggle()
            case "," where !quoted: rows[rows.count - 1].append("")
            case "\n" where !quoted: rows.append([""])
            case "\r" where !quoted: break
            default: rows[rows.count - 1][rows[rows.count - 1].count - 1].unicodeScalars.append(scalar)
            }
        }
        #expect(rows.count == 3, "header, one network, and the empty end")
        #expect(rows[1].count == CSVExport.columns.count)
        #expect(rows[1][0].hasPrefix("'") || rows[1][0].hasPrefix("x"))
    }

    @Test("Names are shown on one line, without characters that reorder text")
    func displayNames() {
        #expect(records([sighting("Cafe\r\nWi-Fi\u{202E}gnp\u{0}")])[0].displayName == "Cafe\u{FFFD}\u{FFFD}Wi-Fi\u{FFFD}gnp\u{FFFD}")
        #expect(records([sighting("Büro 👩‍💻 مقهى")])[0].displayName == "Büro 👩‍💻 مقهى")
    }

    @Test("Random and damaged beacons never crash the decoder or the chart's numbers")
    func fuzz() throws {
        var random = Random(state: 42)
        let ids: [UInt8] = [0, 1, 3, 5, 7, 11, 45, 48, 54, 61, 70, 127, 191, 192, 221, 244, 255]
        for _ in 0..<40_000 {
            var bytes: [UInt8] = []
            for _ in 0..<Int.random(in: 0...6, using: &random) {
                let length = Int.random(in: 0...30, using: &random)
                bytes.append(ids.randomElement(using: &random)!)
                bytes.append(UInt8(Bool.random(using: &random) ? length : Int.random(in: 0...255, using: &random)))
                bytes += (0..<length).map { _ in UInt8.random(in: 0...255, using: &random) }
            }
            let info = BeaconInfo.decode(bytes: bytes)
            _ = (info.wpaVersions, info.roamingStandards)
            for band in Band.allCases {
                let placement = ChannelPlacement(band: band, primary: info.dsChannel ?? 1, width: info.operatingWidth ?? .mhz20, center: info.centerChannel ?? 1)
                #expect(placement.lowerFrequency.isFinite && placement.coveredChannels.count == placement.width.subchannels)
                #expect((info.maxRate(on: band, width: placement.width) ?? 0).isFinite)
            }
        }
    }

    @Test("Only one network is marked as yours when macOS withholds addresses")
    func oneCurrentNetwork() {
        let connection = ConnectionInfo(interfaceName: "en0", isPoweredOn: true, isAssociated: true, ssid: nil, bssid: nil, rssi: -50, noise: -95,
                                        transmitRate: 800, band: .ghz5, channel: 36, width: .mhz80, security: nil, generation: nil, countryCode: nil, supportsSixGHz: false)
        var tracker = NetworkTracker()
        let registry = OUIRegistry(lines: "")
        tracker.ingest(ScanFrame(connection: connection, observations: [sighting(nil, bssid: nil, rssi: -50)], namesRevealed: false), at: Self.start, registry: registry)
        // The next scan misses it and sees a much weaker one on the same channel.
        tracker.ingest(ScanFrame(connection: connection, observations: [sighting(nil, bssid: nil, rssi: -80)], namesRevealed: false), at: Self.start.addingTimeInterval(20), registry: registry)
        #expect(tracker.networks.count == 2)
        #expect(tracker.networks.filter(\.isCurrent).count == 1)
    }

    /// A cheap transmitter can invent a new access point in every beacon.
    @Test("A flood of made-up networks stays bounded and quick")
    func beaconFlood() {
        var random = Random(state: 9)
        var tracker = NetworkTracker()
        var history = SignalHistory()
        let registry = OUIRegistry(lines: "")
        let own = "a4:2b:b0:00:00:01"
        var worst = Duration.zero
        for scan in 0..<8 {
            let date = Self.start.addingTimeInterval(Double(scan) * 20)
            let fake = (0..<2_000).map { _ in
                sighting("Free Wi-Fi \(random.next() % 10_000)", bssid: (0..<6).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &random)) }.joined(separator: ":"),
                         rssi: Int.random(in: -90 ... -40, using: &random))
            }
            let frame = ScanFrame(connection: nil, observations: [sighting("Home", bssid: own, rssi: -60)] + fake, namesRevealed: true)
            let time = ContinuousClock().measure {
                let seen = tracker.ingest(frame, at: date, registry: registry)
                let networks = tracker.networks
                history.record(networks, seen: seen, at: date)
                _ = Advisor.advice(networks: networks, connection: nil, history: history, now: date)
                for band in Band.allCases { _ = BandPlan(band: band, networks: networks, connection: nil) }
            }
            worst = max(worst, time)
        }
        print("[perf] beacon flood: \(tracker.records.count) networks, slowest scan \(worst)")
        #expect(tracker.records[own] != nil)
        #expect(tracker.records.count == NetworkTracker.maximumNetworks)
        #expect(worst < .seconds(2))
    }
}
