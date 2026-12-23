import Foundation
import Testing
@testable import SignalwiseCore

/// Hand-assembled beacons (Resources/*.hex), byte for byte from the 802.11-2020 and 802.11be element layouts.
/// They don't come from `BeaconBuilder`, so the parser is checked against the spec rather than against itself.
func vector(_ name: String) throws -> [UInt8] {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "hex", subdirectory: "Resources"))
    let hex = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    var bytes: [UInt8] = []
    var index = hex.startIndex
    while index < hex.endIndex {
        let next = hex.index(index, offsetBy: 2)
        bytes.append(try #require(UInt8(hex[index..<next], radix: 16)))
        index = next
    }
    return bytes
}

@Suite("Information elements")
struct InformationElementTests {
    @Test func splitsElementsAndExtensions() throws {
        let reader = InformationElementReader(bytes: try vector("wifi6-5ghz-wpa2wpa3"))
        #expect(!reader.isTruncated)
        #expect(reader.elements.first?.id == ElementID.ssid)
        #expect(reader.firstExtension(ElementID.extHECapabilities) != nil)
        #expect(reader.firstExtension(ElementID.extHEOperation)?.body.count == 6)
        #expect(reader.vendor(oui: [0x00, 0x50, 0xF2], type: 2) != nil)
        #expect(reader.elements.map(\.name).contains("HE Operation"))
        #expect(reader.elements.map(\.name).contains("WMM (vendor)"))
    }

    @Test func truncatedDataStopsCleanly() throws {
        let reader = InformationElementReader(bytes: try vector("truncated"))
        #expect(reader.isTruncated)
        #expect(reader.first(ElementID.ssid) != nil)
        #expect(reader.first(ElementID.rsn) == nil)
        let info = BeaconInfo.decode(bytes: try vector("truncated"))
        #expect(info.isTruncated)
        #expect(info.ssid == "Hollis 4B")
    }

    @Test func emptyAndGarbageNeverCrash() {
        #expect(InformationElementReader(bytes: []).elements.isEmpty)
        #expect(InformationElementReader(bytes: [0x00]).isTruncated)
        // An extension element with no body, and an element claiming more bytes than exist.
        #expect(InformationElementReader(bytes: [0xFF, 0x00, 0x30, 0x10, 0x01]).isTruncated)
        for seed in 0..<200 {
            var rng = SeededGenerator(seed: UInt64(seed))
            let bytes = (0..<Int.random(in: 0..<300, using: &rng)).map { _ in UInt8.random(in: 0...255, using: &rng) }
            _ = BeaconInfo.decode(bytes: bytes)
        }
    }
}

@Suite("Beacon decoding")
struct BeaconDecodingTests {
    @Test func wifi6HomeRouter() throws {
        let info = BeaconInfo.decode(bytes: try vector("wifi6-5ghz-wpa2wpa3"))
        #expect(info.ssid == "Hollis 4B")
        #expect(!info.isHidden)
        #expect(info.supportedRates == [6, 9, 12, 18, 24, 36, 48, 54])
        #expect(info.basicRates == [6, 12, 24])
        #expect(info.dsChannel == 36)
        #expect(info.dtimPeriod == 3)
        #expect(info.countryCode == "US")
        #expect(info.countryEnvironment == "Any")
        #expect(info.stationCount == 3)
        #expect(abs((info.channelUtilization ?? 0) - 26.0 / 255) < 0.001)
        #expect(info.hasHT && info.hasVHT && info.hasHE && !info.hasEHT)
        #expect(info.generation(on: .ghz5) == .wifi6)
        #expect(info.spatialStreams == 2)
        #expect(info.operatingWidth == .mhz80)
        #expect(info.centerChannel == 42)
        #expect(info.bssColor == 33)
        #expect(info.radioMeasurement && info.neighborReport)
        #expect(info.bssTransition)
        #expect(info.mobilityDomain == nil)
        #expect(info.roamingStandards == ["802.11k", "802.11v"])
        #expect(info.wmm)
        #expect(info.rsn?.akmSuites == [.psk, .sae])
        #expect(info.rsn?.mfpCapable == true && info.rsn?.mfpRequired == false)
        #expect(info.wpaVersions == ["WPA2", "WPA3"])
        #expect(SecurityKind.from(rsn: info.rsn, wpa: info.wpa, oweTransition: false, privacy: nil) == .wpa2WPA3Personal)
        #expect(info.maxRate(on: .ghz5, width: .mhz80) == 1201)
    }

    @Test func legacyWPARouter() throws {
        let info = BeaconInfo.decode(bytes: try vector("legacy-24ghz-wpa-tkip"))
        #expect(info.ssid == "OldRouter")
        #expect(info.supportedRates == [1, 2, 5.5, 6, 9, 11, 12, 18, 24, 36, 48, 54])
        #expect(info.basicRates == [1, 2, 5.5, 11])
        #expect(!info.hasHT)
        #expect(info.generation(on: .ghz2_4) == .legacy)
        #expect(info.rsn == nil)
        #expect(info.wpa?.groupCipher == .tkip)
        #expect(info.wpa?.akmSuites == [.psk])
        #expect(SecurityKind.from(rsn: info.rsn, wpa: info.wpa, oweTransition: false, privacy: nil) == .wpa)
        #expect(SecurityKind.wpa.isWeak)
        #expect(info.maxRate(on: .ghz2_4, width: .mhz20) == 54)
    }

    @Test func hiddenWiFi7On6GHzAt320MHz() throws {
        let info = BeaconInfo.decode(bytes: try vector("hidden-6ghz-wifi7-320"))
        #expect(info.isHidden)
        #expect(info.ssid == nil)
        #expect(info.requiresSAEH2E)
        #expect(info.hasHE && info.hasEHT)
        #expect(info.generation(on: .ghz6) == .wifi7)
        #expect(info.spatialStreams == 4)
        #expect(info.supports160MHz)
        #expect(info.dsChannel == 101)
        #expect(info.operatingWidth == .mhz320)
        #expect(info.centerChannel == 95)
        #expect(info.sixGHzPowerType == "Standard power")
        #expect(info.countryCode == "GB")
        #expect(info.rsn?.mfpRequired == true)
        #expect(SecurityKind.from(rsn: info.rsn, wpa: nil, oweTransition: false, privacy: nil) == .wpa3Personal)
        #expect(info.maxRate(on: .ghz6, width: .mhz320).map { Int($0.rounded()) } == 11530)
    }

    @Test func enterpriseWithFastRoamingAt160MHz() throws {
        let info = BeaconInfo.decode(bytes: try vector("enterprise-5ghz-160-ft"))
        #expect(info.ssid == "Atrium-Staff")
        #expect(info.countryCode == "DE")
        #expect(info.countryEnvironment == "Indoor")
        #expect(info.stationCount == 28)
        #expect(info.operatingWidth == .mhz160)
        #expect(info.centerChannel == 114)
        #expect(!info.isEightyPlusEighty)
        #expect(info.spatialStreams == 3)
        #expect(info.supports160MHz)
        #expect(info.suBeamformer && info.muBeamformer)
        #expect(info.generation(on: .ghz5) == .wifi5)
        #expect(info.mobilityDomain == 0x1234)
        #expect(info.fastTransitionOverDS)
        #expect(info.roamingStandards == ["802.11r"])
        #expect(info.rsn?.akmSuites == [.ieee8021X, .ft8021X])
        #expect(SecurityKind.from(rsn: info.rsn, wpa: nil, oweTransition: false, privacy: nil) == .wpa2Enterprise)
        #expect(info.maxRate(on: .ghz5, width: .mhz160).map { Int($0.rounded()) } == 2600)
    }

    @Test func mcsMapStreams() {
        #expect(BeaconInfo.streams(inMCSMap: 0xFFFF) == 0)
        #expect(BeaconInfo.streams(inMCSMap: 0xFFFE) == 1)
        #expect(BeaconInfo.streams(inMCSMap: 0xFFEA) == 3)
        #expect(BeaconInfo.streams(inMCSMap: 0xAAAA) == 8)
    }
}

@Suite("Encoder round trip")
struct BeaconBuilderTests {
    /// The fixture encoder must produce beacons the parser reads back exactly, for every band, width and
    /// security the fixtures use.
    @Test(arguments: [
        ChannelPlacement(band: .ghz2_4, primary: 6, width: .mhz20),
        ChannelPlacement(band: .ghz2_4, primary: 1, width: .mhz40),
        ChannelPlacement(band: .ghz2_4, primary: 11, width: .mhz40),
        ChannelPlacement(band: .ghz5, primary: 44, width: .mhz80),
        ChannelPlacement(band: .ghz5, primary: 104, width: .mhz160),
        ChannelPlacement(band: .ghz5, primary: 157, width: .mhz40),
        ChannelPlacement(band: .ghz6, primary: 37, width: .mhz160),
        ChannelPlacement(band: .ghz6, primary: 101, width: .mhz320),
        ChannelPlacement(band: .ghz6, primary: 21, width: .mhz80),
    ])
    func roundTrip(_ placement: ChannelPlacement) {
        let generation: WiFiGeneration = placement.width == .mhz320 ? .wifi7 : placement.band == .ghz6 ? .wifi6E : .wifi6
        var options = BeaconBuilder.Options(ssid: "Round Trip", placement: placement, generation: generation, streams: 3, security: .wpa3Personal)
        options.fastTransition = true
        let info = BeaconInfo.decode(BeaconBuilder.beacon(options))
        #expect(info.ssid == "Round Trip")
        #expect(info.operatingWidth == placement.width)
        #expect(info.centerChannel == placement.center)
        #expect(info.spatialStreams == 3)
        #expect(info.generation(on: placement.band) == generation)
        #expect(info.roamingStandards.contains("802.11r"))
    }

    @Test(arguments: SecurityKind.allCases.filter { $0 != .unknown && $0 != .wep })
    func securityRoundTrip(_ security: SecurityKind) {
        let options = BeaconBuilder.Options(ssid: "S", placement: .init(band: .ghz5, primary: 36, width: .mhz20),
                                            generation: .wifi5, streams: 1, security: security)
        let info = BeaconInfo.decode(BeaconBuilder.beacon(options))
        #expect(SecurityKind.from(rsn: info.rsn, wpa: info.wpa, oweTransition: info.oweTransition, privacy: nil) == security)
    }
}
