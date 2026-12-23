import Foundation

/// Encodes information elements the way access points put them in beacons (IEEE 802.11-2020, 802.11ax and
/// 802.11be layouts). Used to build the recorded fixtures and by tests; the parser never depends on it.
public struct BeaconBuilder: Sendable {
    public struct Options: Sendable {
        public var ssid: String?
        public var band: Band
        public var placement: ChannelPlacement
        public var generation: WiFiGeneration
        public var streams: Int
        public var security: SecurityKind
        public var countryCode: String?
        public var countryEnvironment: UInt8 = 0x20
        public var radioMeasurement = false
        public var fastTransition = false
        public var bssTransition = false
        public var stations: Int?
        public var utilization: Double?
        public var wps = false
        public var bssColor = 1
        public var beamforming = true
        public var sixGHzStandardPower = false

        public init(ssid: String?, placement: ChannelPlacement, generation: WiFiGeneration, streams: Int,
                    security: SecurityKind, countryCode: String? = "US") {
            self.ssid = ssid
            band = placement.band
            self.placement = placement
            self.generation = generation
            self.streams = streams
            self.security = security
            self.countryCode = countryCode
        }
    }

    public private(set) var bytes: [UInt8] = []

    public init() {}

    public mutating func element(_ id: UInt8, _ body: [UInt8]) {
        precondition(body.count <= 255)
        bytes.append(id)
        bytes.append(UInt8(body.count))
        bytes.append(contentsOf: body)
    }

    public mutating func extensionElement(_ extensionID: UInt8, _ body: [UInt8]) {
        element(ElementID.extensionElement, [extensionID] + body)
    }

    public var data: Data { Data(bytes) }

    // MARK: Whole beacons

    public static func beacon(_ o: Options) -> Data {
        var b = BeaconBuilder()
        let p = o.placement
        b.element(ElementID.ssid, o.ssid.map { Array($0.utf8.prefix(32)) } ?? [])
        if o.band == .ghz2_4 {
            b.element(ElementID.supportedRates, [0x82, 0x84, 0x8B, 0x96, 0x0C, 0x12, 0x18, 0x24])
        } else {
            var rates: [UInt8] = [0x8C, 0x12, 0x98, 0x24, 0xB0, 0x48, 0x60, 0x6C]
            if o.band == .ghz6 && (o.security == .wpa3Personal) { rates[7] = 0xFB } // SAE H2E only selector
            b.element(ElementID.supportedRates, rates)
        }
        if o.band != .ghz6 { b.element(ElementID.dsParameterSet, [UInt8(p.primary)]) }
        b.element(ElementID.tim, [0x00, 0x01, 0x00, 0x00])
        if let cc = o.countryCode, cc.utf8.count == 2 {
            var body = Array(cc.utf8) + [o.band == .ghz6 ? 0x04 : o.countryEnvironment]
            switch o.band {
            case .ghz2_4: body += [1, 11, 30]
            case .ghz5: body += [36, 4, 23, 52, 4, 23, 100, 12, 30, 149, 5, 30]
            case .ghz6: body += [201, 0, 0]
            }
            if body.count % 2 == 1 { body.append(0) }
            b.element(ElementID.country, body)
        }
        if let stations = o.stations {
            let utilization = UInt8(min(255, max(0, (o.utilization ?? 0.1) * 255)))
            b.element(ElementID.bssLoad, [UInt8(stations & 0xFF), UInt8(stations >> 8), utilization, 0x00, 0x00])
        }
        if o.band == .ghz2_4 { b.element(ElementID.erp, [0x00]) }
        if o.band != .ghz6 && o.generation >= .wifi4 {
            b.element(ElementID.htCapabilities, htCapabilities(o))
        }
        if o.band == .ghz2_4 { b.element(ElementID.extendedSupportedRates, [0x30, 0x48, 0x60, 0x6C]) }
        if let rsn = rsn(o.security) { b.element(ElementID.rsn, rsn) }
        if o.fastTransition { b.element(ElementID.mobilityDomain, [0x5A, 0x3C, 0x01]) }
        if o.band != .ghz6 && o.generation >= .wifi4 {
            b.element(ElementID.htOperation, htOperation(o))
        }
        if o.radioMeasurement { b.element(ElementID.rmEnabledCapabilities, [0x73, 0xD0, 0x00, 0x00, 0x0C]) }
        var extended = [UInt8](repeating: 0, count: 8)
        extended[0] = 0x04
        if o.bssTransition { extended[2] |= 0x08 }
        extended[7] = 0x40
        b.element(ElementID.extendedCapabilities, extended)
        if o.band == .ghz5 && o.generation >= .wifi5 {
            b.element(ElementID.vhtCapabilities, vhtCapabilities(o))
            b.element(ElementID.vhtOperation, vhtOperation(o))
        }
        if o.generation >= .wifi6 {
            b.extensionElement(ElementID.extHECapabilities, heCapabilities(o))
            b.extensionElement(ElementID.extHEOperation, heOperation(o))
            b.extensionElement(ElementID.extMUEDCA, [0x00, 0x03, 0xA4, 0x08, 0x20, 0xA4, 0x08, 0x40, 0x43, 0x08, 0x60, 0x32, 0x08])
        }
        if o.band == .ghz6 { b.extensionElement(ElementID.extHE6GHzBandCapabilities, [0x3D, 0x06]) }
        if o.generation == .wifi7 {
            b.extensionElement(ElementID.extEHTOperation, ehtOperation(o))
            b.extensionElement(ElementID.extEHTCapabilities, [0x00, 0x00, 0xE2, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
                                                              0x22, 0x22, 0x22, 0x22])
        }
        if o.security == .wpa || o.security == .wpaWpa2 {
            b.element(ElementID.vendorSpecific, [0x00, 0x50, 0xF2, 0x01, 0x01, 0x00, 0x00, 0x50, 0xF2, 0x02, 0x01, 0x00,
                                                 0x00, 0x50, 0xF2, 0x02, 0x01, 0x00, 0x00, 0x50, 0xF2, 0x02])
        }
        b.element(ElementID.vendorSpecific, [0x00, 0x50, 0xF2, 0x02, 0x01, 0x01, 0x80, 0x00, 0x03, 0xA4, 0x00, 0x00,
                                             0x27, 0xA4, 0x00, 0x00, 0x42, 0x43, 0x5E, 0x00, 0x62, 0x32, 0x2F, 0x00])
        if o.wps {
            b.element(ElementID.vendorSpecific, [0x00, 0x50, 0xF2, 0x04, 0x10, 0x4A, 0x00, 0x01, 0x10, 0x10, 0x44, 0x00, 0x01, 0x02])
        }
        return b.data
    }

    static func rsn(_ security: SecurityKind) -> [UInt8]? {
        let ccmp: [UInt8] = [0x00, 0x0F, 0xAC, 0x04]
        let tkip: [UInt8] = [0x00, 0x0F, 0xAC, 0x02]
        func akm(_ type: UInt8) -> [UInt8] { [0x00, 0x0F, 0xAC, type] }
        var group = ccmp
        var pairwise = [ccmp]
        var akms: [[UInt8]]
        var capabilities: UInt16 = 0x000C
        switch security {
        case .open, .wep, .wpa, .unknown: return nil
        case .wpaWpa2: group = tkip; pairwise = [ccmp, tkip]; akms = [akm(2)]
        case .wpa2Personal: akms = [akm(2)]
        case .wpa2WPA3Personal: akms = [akm(2), akm(8)]; capabilities |= 0x0080
        case .wpa3Personal: akms = [akm(8)]; capabilities |= 0x00C0
        case .owe: akms = [akm(18)]; capabilities |= 0x00C0
        case .wpa2Enterprise: akms = [akm(1)]
        case .wpa3Enterprise: akms = [akm(5)]; capabilities |= 0x00C0
        }
        var body: [UInt8] = [0x01, 0x00] + group
        body += [UInt8(pairwise.count), 0x00] + pairwise.flatMap { $0 }
        body += [UInt8(akms.count), 0x00] + akms.flatMap { $0 }
        body += [UInt8(capabilities & 0xFF), UInt8(capabilities >> 8)]
        return body
    }

    static func htCapabilities(_ o: Options) -> [UInt8] {
        var info: UInt16 = 0x000C | 0x0020 // SM power save disabled, short GI 20
        if o.placement.width >= .mhz40 || o.band == .ghz5 { info |= 0x0002 | 0x0040 }
        var body: [UInt8] = [UInt8(info & 0xFF), UInt8(info >> 8), 0x17]
        var mcs = [UInt8](repeating: 0, count: 16)
        for stream in 0..<min(4, o.streams) { mcs[stream] = 0xFF }
        body += mcs
        body += [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]
        return body
    }

    static func htOperation(_ o: Options) -> [UInt8] {
        let p = o.placement
        var info: UInt8 = 0
        if p.width >= .mhz40 {
            info = (p.center >= p.primary ? 0x01 : 0x03) | 0x04
            if p.width > .mhz40 {
                // HT only knows 40 MHz: the secondary is the other half of the primary 40.
                let secondaryAbove = ((p.primary - (p.band == .ghz5 ? 36 : 1)) / 4) % 2 == 0
                info = (secondaryAbove ? 0x01 : 0x03) | 0x04
            }
        }
        var body: [UInt8] = [UInt8(p.primary), info]
        body += [UInt8](repeating: 0, count: 20)
        return body
    }

    static func mcsMap(streams: Int, value: UInt16) -> UInt16 {
        var map: UInt16 = 0xFFFF
        for stream in 0..<min(8, streams) {
            map &= ~(0x3 << (stream * 2))
            map |= value << (stream * 2)
        }
        return map
    }

    static func vhtCapabilities(_ o: Options) -> [UInt8] {
        var info: UInt32 = 0x0000_0002 | 0x20 // max MPDU 11454, short GI 80
        if o.placement.width >= .mhz160 { info |= (1 << 2) | 0x40 }
        if o.beamforming { info |= (1 << 11) | (1 << 19) }
        let map = mcsMap(streams: o.streams, value: 0b10)
        return [UInt8(info & 0xFF), UInt8((info >> 8) & 0xFF), UInt8((info >> 16) & 0xFF), UInt8(info >> 24),
                UInt8(map & 0xFF), UInt8(map >> 8), 0x00, 0x00, UInt8(map & 0xFF), UInt8(map >> 8), 0x00, 0x20]
    }

    static func vhtOperation(_ o: Options) -> [UInt8] {
        let p = o.placement
        switch p.width {
        case .mhz20, .mhz40: return [0x00, 0x00, 0x00, 0xFC, 0xFF]
        case .mhz80: return [0x01, UInt8(p.center), 0x00, 0xFC, 0xFF]
        case .mhz160, .mhz320:
            let primary80 = p.primary < p.center ? p.center - 8 : p.center + 8
            return [0x01, UInt8(primary80), UInt8(p.center), 0xFC, 0xFF]
        }
    }

    static func heCapabilities(_ o: Options) -> [UInt8] {
        var mac: [UInt8] = [0x05, 0x00, 0x08, 0x12, 0x00, 0x10]
        mac[0] |= 0x04 // TWT responder
        var phy = [UInt8](repeating: 0, count: 11)
        switch o.band {
        case .ghz2_4: phy[0] = o.placement.width >= .mhz40 ? 0x02 : 0x00
        case .ghz5, .ghz6: phy[0] = 0x04 | (o.placement.width >= .mhz160 ? 0x08 : 0x00)
        }
        phy[1] = 0x20
        phy[3] = 0x80
        let map = mcsMap(streams: o.streams, value: 0b10)
        var body = mac + phy + [UInt8(map & 0xFF), UInt8(map >> 8), UInt8(map & 0xFF), UInt8(map >> 8)]
        if phy[0] & 0x08 != 0 { body += [UInt8(map & 0xFF), UInt8(map >> 8), UInt8(map & 0xFF), UInt8(map >> 8)] }
        body += [0x3B, 0x1C, 0xC7, 0x71, 0x1C, 0xC7, 0x71]
        return body
    }

    static func heOperation(_ o: Options) -> [UInt8] {
        let p = o.placement
        var parameters: UInt32 = 0x04 | (0x3FF << 4) // default PE duration, TXOP RTS threshold disabled
        if o.band == .ghz6 { parameters |= 1 << 17 }
        var body: [UInt8] = [UInt8(parameters & 0xFF), UInt8((parameters >> 8) & 0xFF), UInt8((parameters >> 16) & 0xFF)]
        body.append(UInt8(o.bssColor & 0x3F))
        body += [0xFC, 0xFF]
        if o.band == .ghz6 {
            let widthCode: UInt8
            var ccfs0 = p.center
            var ccfs1 = 0
            switch min(p.width, .mhz160) {
            case .mhz20: widthCode = 0
            case .mhz40: widthCode = 1
            case .mhz80: widthCode = 2
            default:
                widthCode = 3
                let center160 = p.width == .mhz320 ? ChannelPlacement.standardCenter(band: .ghz6, primary: p.primary, width: .mhz160) : p.center
                ccfs0 = p.primary < center160 ? center160 - 8 : center160 + 8
                ccfs1 = center160
            }
            if p.width == .mhz320 {
                // HE can't describe 320 MHz; it reports the primary 160 and EHT Operation carries the rest.
                _ = ccfs0
            }
            let control = widthCode | ((o.sixGHzStandardPower ? 1 : 0) << 3)
            body += [UInt8(p.primary), control, UInt8(ccfs0), UInt8(ccfs1), 0x06]
        }
        return body
    }

    static func ehtOperation(_ o: Options) -> [UInt8] {
        let p = o.placement
        let widthCode: UInt8
        var ccfs0 = p.center
        var ccfs1 = 0
        switch p.width {
        case .mhz20: widthCode = 0
        case .mhz40: widthCode = 1
        case .mhz80: widthCode = 2
        case .mhz160:
            widthCode = 3
            ccfs0 = p.primary < p.center ? p.center - 8 : p.center + 8
            ccfs1 = p.center
        case .mhz320:
            widthCode = 4
            ccfs0 = p.primary < p.center ? p.center - 16 : p.center + 16
            ccfs1 = p.center
        }
        return [0x01, 0x44, 0x44, 0x44, 0x44, widthCode, UInt8(ccfs0), UInt8(ccfs1)]
    }
}
