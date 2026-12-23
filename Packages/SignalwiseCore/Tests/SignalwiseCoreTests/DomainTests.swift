import Foundation
import Testing
@testable import SignalwiseCore

/// The recorded fixtures at the repository root (`Fixtures/`), shared with the app's Debug fixture mode.
func fixture(_ name: String) throws -> FixtureFile {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../Fixtures").standardized
    return try FixtureFile.load(Data(contentsOf: root.appendingPathComponent(name + ".json")))
}

/// Replays every frame of a fixture into a tracker and history, ten seconds apart.
func replay(_ file: FixtureFile, start: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> (NetworkTracker, SignalHistory, Date) {
    var tracker = NetworkTracker()
    var history = SignalHistory()
    var now = start
    for frame in file.frames {
        now = start.addingTimeInterval(frame.offset)
        let seen = tracker.ingest(frame, at: now, registry: .shared)
        history.record(tracker.networks, seen: seen, at: now)
        if let connection = frame.connection { history.recordConnection(connection, at: now) }
    }
    return (tracker, history, now)
}

@Suite("Channels")
struct ChannelTests {
    @Test func frequencies() {
        #expect(Band.ghz2_4.frequency(ofChannel: 1) == 2412)
        #expect(Band.ghz2_4.frequency(ofChannel: 13) == 2472)
        #expect(Band.ghz2_4.frequency(ofChannel: 14) == 2484)
        #expect(Band.ghz5.frequency(ofChannel: 36) == 5180)
        #expect(Band.ghz5.frequency(ofChannel: 165) == 5825)
        #expect(Band.ghz6.frequency(ofChannel: 1) == 5955)
        #expect(Band.ghz6.frequency(ofChannel: 2) == 5935)
        #expect(Band.ghz6.frequency(ofChannel: 233) == 7115)
        #expect(Band.ghz5.channel(atFrequency: 5745) == 149)
    }

    @Test func standardCentres() {
        #expect(ChannelPlacement.standardCenter(band: .ghz5, primary: 44, width: .mhz80) == 42)
        #expect(ChannelPlacement.standardCenter(band: .ghz5, primary: 157, width: .mhz40) == 159)
        #expect(ChannelPlacement.standardCenter(band: .ghz5, primary: 100, width: .mhz160) == 114)
        #expect(ChannelPlacement.standardCenter(band: .ghz5, primary: 165, width: .mhz20) == 165)
        #expect(ChannelPlacement.standardCenter(band: .ghz6, primary: 37, width: .mhz80) == 39)
        #expect(ChannelPlacement.standardCenter(band: .ghz6, primary: 37, width: .mhz160) == 47)
        #expect(ChannelPlacement.standardCenter(band: .ghz6, primary: 101, width: .mhz320) == 95)
        #expect(ChannelPlacement.standardCenter(band: .ghz2_4, primary: 1, width: .mhz40) == 3)
        #expect(ChannelPlacement.standardCenter(band: .ghz2_4, primary: 11, width: .mhz40) == 9)
    }

    @Test func overlapFollowsTheSpectrum() {
        let one = ChannelPlacement(band: .ghz2_4, primary: 1, width: .mhz20)
        let three = ChannelPlacement(band: .ghz2_4, primary: 3, width: .mhz20)
        let six = ChannelPlacement(band: .ghz2_4, primary: 6, width: .mhz20)
        let wide = ChannelPlacement(band: .ghz2_4, primary: 1, width: .mhz40)
        #expect(!one.overlaps(six))
        #expect(one.overlaps(three))
        #expect(wide.overlaps(six))
        #expect(one.overlapFraction(with: one) == 1)
        let a = ChannelPlacement(band: .ghz5, primary: 36, width: .mhz80)
        let b = ChannelPlacement(band: .ghz5, primary: 48, width: .mhz20)
        #expect(a.overlaps(b))
        #expect(a.overlapFraction(with: b) == 1)
        #expect(b.overlapFraction(with: a) == 0.25)
        #expect(!a.overlaps(ChannelPlacement(band: .ghz6, primary: 37, width: .mhz80)))
        #expect(a.coveredChannels == [36, 40, 44, 48])
        #expect(wide.coveredChannels == [1, 5])
        #expect(Band.ghz5.isDFS(channel: 100) && !Band.ghz5.isDFS(channel: 149))
    }
}

@Suite("Makers")
struct MakerTests {
    @Test func bundledRegistryLooksUpMakers() {
        let registry = OUIRegistry.shared
        #expect(registry.count > 30_000)
        #expect(registry.maker(for: "f0:ee:7a:12:34:56") == "Apple")
        #expect(registry.maker(for: "D4-24-DD-00-11-22")?.hasPrefix("AVM") == true)
        #expect(registry.maker(for: "34F716AABBCC")?.uppercased().hasPrefix("TP-LINK") == true)
        #expect(registry.maker(for: "not an address") == nil)
    }

    @Test func randomisedAddressesHaveNoMaker() {
        // f2: the locally administered bit is set.
        #expect(OUIRegistry.isRandomized("f2:ee:7a:12:34:56"))
        #expect(!OUIRegistry.isRandomized("f0:ee:7a:12:34:56"))
        #expect(OUIRegistry.shared.maker(for: "f2:ee:7a:12:34:56") == nil)
    }

    @Test func shortNames() {
        #expect(OUIRegistry.shortName("TP-LINK TECHNOLOGIES CO.,LTD.") == "TP-LINK")
        #expect(OUIRegistry.shortName("Apple, Inc.") == "Apple")
        #expect(OUIRegistry.shortName("Ubiquiti Inc") == "Ubiquiti")
        #expect(OUIRegistry.shortName("Sagemcom Broadband SAS") == "Sagemcom Broadband")
    }
}

@Suite("Fixtures and tracking")
struct TrackingTests {
    @Test func apartmentHas150NetworksOnThreeBands() throws {
        let file = try fixture("apartment-150")
        let (tracker, history, _) = replay(file)
        let networks = tracker.networks
        #expect(networks.count == 150)
        let bands = Dictionary(grouping: networks, by: \.band).mapValues(\.count)
        #expect(bands[.ghz2_4] == 68)
        #expect(bands[.ghz5] == 61)
        #expect(bands[.ghz6] == 21)
        #expect(networks.filter(\.isCurrent).count == 1)
        #expect(networks.first(where: \.isCurrent)?.name == "Corner Flat")
        #expect(networks.contains { $0.isHidden })
        #expect(networks.contains { $0.isRandomizedAddress && $0.maker == nil })
        #expect(networks.filter { $0.maker != nil }.count > 100)
        #expect(networks.contains { $0.placement.width == .mhz320 })
        // Every network decoded a beacon, and its decoded width agrees with what CoreWLAN reported.
        for network in networks {
            #expect(network.beacon != nil)
            #expect(network.placement.width == network.observation.width)
        }
        // Colours are stable per network.
        let colors = Dictionary(uniqueKeysWithValues: networks.map { ($0.id, $0.colorIndex) })
        #expect(colors.values.allSatisfy { (0..<12).contains($0) })
        #expect(NetworkRecord.colorIndex(for: "08:f0:1e:4a:21:10", paletteSize: 12) == colors["08:f0:1e:4a:21:10"])
        // History has one series per network that was seen, with up to 12 samples.
        #expect(history.series.count == 150)
        #expect(history.samples(for: "08:f0:1e:4a:21:10").count == 12)
    }

    @Test func namesHiddenNetworksKeepStableIdentities() throws {
        let file = try fixture("names-hidden")
        let (tracker, _, _) = replay(file)
        let networks = tracker.networks
        // Matching by band, channel, width and nearest signal keeps it close to the real 150.
        #expect(networks.count >= 145 && networks.count <= 165)
        #expect(networks.allSatisfy { $0.name == nil && $0.address == nil && $0.beacon == nil })
        #expect(networks.allSatisfy { $0.displayName == "Name hidden" })
        #expect(!tracker.namesRevealed)
        #expect(networks.filter(\.isCurrent).count == 1)
    }

    @Test func realRecordingLoads() throws {
        let file = try fixture("recorded-mac-location-off")
        let (tracker, _, _) = replay(file)
        #expect(tracker.networks.count == 9)
        #expect(tracker.connection?.band == .ghz5)
        #expect(tracker.networks.allSatisfy { $0.security == .unknown && $0.generation == nil })
    }

    @Test func staleNetworksAreForgotten() throws {
        var tracker = NetworkTracker(retention: 60)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let a = Sighting(ssid: "A", bssid: "00:11:22:33:44:55", rssi: -50, noise: -90, band: .ghz5, channel: 36, width: .mhz20)
        let b = Sighting(ssid: "B", bssid: "00:11:22:33:44:66", rssi: -60, noise: -90, band: .ghz5, channel: 40, width: .mhz20)
        tracker.ingest(ScanFrame(connection: nil, observations: [a, b], namesRevealed: true), at: start, registry: .shared)
        tracker.ingest(ScanFrame(connection: nil, observations: [a], namesRevealed: true), at: start.addingTimeInterval(30), registry: .shared)
        #expect(tracker.networks.count == 2)
        #expect(tracker.records["00:11:22:33:44:66"]?.lastSeen == start)
        #expect(tracker.records["00:11:22:33:44:55"]?.firstSeen == start)
        tracker.ingest(ScanFrame(connection: nil, observations: [a], namesRevealed: true), at: start.addingTimeInterval(90), registry: .shared)
        #expect(tracker.networks.map(\.name) == ["A"])
    }

    @Test func newerFormatIsRefused() throws {
        let data = Data(#"{"format": 99, "frames": []}"#.utf8)
        #expect(throws: FixtureFile.LoadError.newerFormat(99)) { try FixtureFile.load(data) }
    }

    @Test func fixturesAreDeterministic() throws {
        let again = try FixtureFactory.quietHouse().encoded()
        let onDisk = try fixture("quiet-house").encoded()
        #expect(again == onDisk)
    }
}

@Suite("Advice")
struct AdviceTests {
    @Test func crowdedApartmentGetsSpecificAdvice() throws {
        let (tracker, history, now) = replay(try fixture("apartment-150"))
        let advice = Advisor.advice(networks: tracker.networks, connection: tracker.connection, history: history, now: now)
        let kinds = Set(advice.map(\.kind))
        // On a crowded 2.4 GHz channel at 40 MHz, far from the router, with WPA2, and the same name on 5 and 6 GHz.
        #expect(kinds.isSuperset(of: [.channel, .band, .width, .security, .distance]))
        let band = try #require(advice.first { $0.kind == .band })
        #expect(band.severity == .suggestion)
        #expect(band.title.contains("6 GHz") || band.title.contains("5 GHz"))
        #expect(advice.first { $0.kind == .security }?.title == "Turn on WPA3 if your router offers it")
        #expect(advice.first { $0.kind == .distance }?.severity == .warning)
        let channel24 = try #require(advice.first { $0.id == "channel-2.4" })
        #expect(channel24.severity == .suggestion)
        #expect([1, 11].contains(channel24.recommendedChannel))
        #expect(advice.first?.severity == .warning)
        // Every piece of advice says what it is based on.
        #expect(advice.allSatisfy { !$0.basis.isEmpty && $0.basis.hasSuffix(".") })
    }

    @Test func quietHouseHasLittleToFix() throws {
        let (tracker, history, now) = replay(try fixture("quiet-house"))
        let advice = Advisor.advice(networks: tracker.networks, connection: tracker.connection, history: history, now: now)
        #expect(!advice.contains { $0.severity == .warning })
        #expect(!advice.contains { $0.kind == .security || $0.kind == .distance || $0.kind == .width })
        let own = try #require(advice.first { $0.id == "channel-5" })
        #expect(own.title == "Channel 149 is a good choice")
        let verdict = ConnectionVerdict(connection: tracker.connection)
        #expect(verdict.grade == .excellent)
    }

    @Test func channelRankingPrefersTheEmptyChannel() {
        let busy = (0..<4).map { index in
            NetworkRecord.make(id: "n\(index)", observation: Sighting(ssid: "N\(index)", bssid: nil, rssi: -55, noise: -90, band: .ghz2_4, channel: index < 2 ? 1 : 6, width: .mhz20),
                               at: Date(), namesRevealed: true, connection: nil, registry: OUIRegistry(lines: ""), previous: nil, paletteSize: 12)
        }
        let ranking = Advisor.ranking(band: .ghz2_4, width: .mhz20, networks: busy, excludedIDs: [])
        #expect(ranking.first?.placement.primary == 11)
        #expect(ranking.first?.networkCount == 0)
        #expect(Advisor.weight(rssi: -95) == 0)
        #expect(Advisor.weight(rssi: -60) == 1)
    }

    @Test func bandPlanAgreesWithTheAdvice() throws {
        let (tracker, history, now) = replay(try fixture("apartment-150"))
        let advice = Advisor.advice(networks: tracker.networks, connection: tracker.connection, history: history, now: now)
        for band in Band.allCases {
            let plan = BandPlan(band: band, networks: tracker.networks, connection: tracker.connection)
            #expect(plan.loads.map(\.channel) == band.axisChannels)
            #expect(plan.ranking.map(\.score) == plan.ranking.map(\.score).sorted())
            #expect((plan.own != nil) == (tracker.connection?.band == band))
            let item = try #require(advice.first { $0.id == "channel-\(band.rawValue)" })
            #expect(plan.ownIsGood == item.title.hasSuffix("is a good choice"))
            if plan.own == nil {
                #expect(item.recommendedChannel == plan.ranking.first?.placement.primary)
            }
        }
        let (house, _, _) = replay(try fixture("quiet-house"))
        #expect(BandPlan(band: .ghz5, networks: house.networks, connection: house.connection).ownIsGood)
        let quiet = BandPlan(band: .ghz6, networks: [], connection: nil)
        #expect(quiet.loads.allSatisfy { $0.level == .clear && $0.networkCount == 0 })
    }

    @Test func verdictGrades() {
        func connection(rssi: Int, noise: Int) -> ConnectionInfo {
            ConnectionInfo(interfaceName: "en0", isPoweredOn: true, isAssociated: true, ssid: nil, bssid: nil, rssi: rssi, noise: noise,
                           transmitRate: 100, band: .ghz5, channel: 36, width: .mhz80, security: .wpa3Personal, generation: .wifi6,
                           countryCode: nil, supportsSixGHz: false)
        }
        #expect(ConnectionVerdict(connection: connection(rssi: -50, noise: -95)).grade == .excellent)
        #expect(ConnectionVerdict(connection: connection(rssi: -62, noise: -94)).grade == .good)
        #expect(ConnectionVerdict(connection: connection(rssi: -72, noise: -92)).grade == .fair)
        #expect(ConnectionVerdict(connection: connection(rssi: -82, noise: -92)).grade == .poor)
        #expect(ConnectionVerdict(connection: nil).grade == .off)
        var off = connection(rssi: 0, noise: 0)
        off.isAssociated = false
        #expect(ConnectionVerdict(connection: off).grade == .disconnected)
    }
}

@Suite("CSV")
struct CSVTests {
    @Test func exportsEveryNetworkWithSafeQuoting() throws {
        let (tracker, _, _) = replay(try fixture("apartment-150"))
        let csv = CSVExport.csv(for: tracker.networks)
        let lines = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        #expect(lines.count == 151)
        #expect(lines[0].hasPrefix("Name,Hidden,Address,Maker,Band,Channel"))
        #expect(csv.contains("Corner Flat"))
        #expect(CSVExport.field("a,b") == "\"a,b\"")
        #expect(CSVExport.field("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(CSVExport.field("=HYPERLINK(1)") == "'=HYPERLINK(1)")
        #expect(CSVExport.field("-67") == "-67")
        #expect(CSVExport.field("-free wifi") == "'-free wifi")
    }
}

@Suite("Performance")
struct PerformanceTests {
    /// A scan of 150 networks must be decoded, tracked and advised on well inside the 200 ms budget.
    @Test func ingestingAFullScanIsFast() throws {
        let file = try fixture("apartment-150")
        var tracker = NetworkTracker()
        _ = OUIRegistry.shared.count
        let clock = ContinuousClock()
        var history = SignalHistory()
        let elapsed = clock.measure {
            for (index, frame) in file.frames.enumerated() {
                let now = Date(timeIntervalSince1970: 1_800_000_000 + Double(index) * 10)
                let seen = tracker.ingest(frame, at: now, registry: .shared)
                history.record(tracker.networks, seen: seen, at: now)
                _ = Advisor.advice(networks: tracker.networks, connection: tracker.connection, history: history, now: now)
            }
        }
        let perScan = elapsed / file.frames.count
        #expect(perScan < .milliseconds(50), "one scan took \(perScan)")
    }
}
