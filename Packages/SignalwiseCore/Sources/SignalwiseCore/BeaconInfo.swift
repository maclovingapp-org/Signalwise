import Foundation

/// The Wi-Fi generation a network advertises.
public enum WiFiGeneration: Int, Codable, Sendable, CaseIterable, Comparable {
    case legacy = 3
    case wifi4 = 4
    case wifi5 = 5
    case wifi6 = 6
    case wifi6E = 66
    case wifi7 = 7

    public var name: String {
        switch self {
        case .legacy: "Legacy"
        case .wifi4: "Wi-Fi 4"
        case .wifi5: "Wi-Fi 5"
        case .wifi6: "Wi-Fi 6"
        case .wifi6E: "Wi-Fi 6E"
        case .wifi7: "Wi-Fi 7"
        }
    }

    /// The short form used in dense tables: "4", "5", "6", "6E", "7", "a/b/g".
    public var shortName: String {
        switch self {
        case .legacy: "a/b/g"
        case .wifi4: "4"
        case .wifi5: "5"
        case .wifi6: "6"
        case .wifi6E: "6E"
        case .wifi7: "7"
        }
    }

    public var standard: String {
        switch self {
        case .legacy: "802.11a/b/g"
        case .wifi4: "802.11n"
        case .wifi5: "802.11ac"
        case .wifi6, .wifi6E: "802.11ax"
        case .wifi7: "802.11be"
        }
    }

    private var order: Int { self == .wifi6E ? 65 : rawValue * 10 }
    public static func < (lhs: WiFiGeneration, rhs: WiFiGeneration) -> Bool { lhs.order < rhs.order }
}

/// Everything Signalwise decodes from a beacon's information elements.
public struct BeaconInfo: Sendable, Hashable, Codable {
    // Identity
    public var ssid: String?
    public var isHidden = false

    // Rates
    /// Supported rates in Mb/s, lowest first; `basicRates` are the ones every client must support.
    public var supportedRates: [Double] = []
    public var basicRates: [Double] = []
    /// The BSS requires SAE hash-to-element (WPA3 H2E only).
    public var requiresSAEH2E = false

    // Channel
    public var dsChannel: Int?
    public var htPrimaryChannel: Int?
    /// 1 = secondary channel above, -1 = below, 0 = none.
    public var htSecondaryOffset: Int = 0
    public var operatingWidth: ChannelWidth?
    public var centerChannel: Int?
    /// 80+80 MHz (two separate 80 MHz segments).
    public var isEightyPlusEighty = false
    public var dtimPeriod: Int?

    // Capabilities
    public var hasHT = false
    public var hasVHT = false
    public var hasHE = false
    public var hasEHT = false
    public var spatialStreams: Int?
    public var supports40MHz = false
    public var supports160MHz = false
    public var shortGuardInterval = false
    public var suBeamformer = false
    public var muBeamformer = false
    public var bssColor: Int?
    public var targetWakeTime = false
    /// 6 GHz access point type: indoor (low power) or standard power.
    public var sixGHzPowerType: String?

    // Security
    public var rsn: RSNInfo?
    public var wpa: RSNInfo?
    public var oweTransition = false

    // Roaming and management
    /// 802.11k (radio measurement and neighbour reports).
    public var radioMeasurement = false
    public var neighborReport = false
    /// 802.11r (fast BSS transition): the mobility domain ID.
    public var mobilityDomain: Int?
    public var fastTransitionOverDS = false
    /// 802.11v (BSS transition management).
    public var bssTransition = false
    /// Hotspot 2.0 / Passpoint interworking.
    public var interworking = false
    public var hotspot20 = false
    public var wmm = false
    public var wps = false

    // Regulatory and load
    public var countryCode: String?
    /// "Indoor", "Outdoor", "Any" or nil.
    public var countryEnvironment: String?
    public var stationCount: Int?
    /// Channel utilisation the access point reports, 0 to 1.
    public var channelUtilization: Double?
    public var multipleBSSID = false

    /// Every element in the order it appeared, for the inspector's raw list.
    public var elements: [ElementSummary] = []
    public var isTruncated = false
    /// Raw operation fields, kept for the inspector and for width resolution.
    public var operation = OperationFields()

    public struct ElementSummary: Sendable, Hashable, Codable, Identifiable {
        public var id: Int
        public var elementID: UInt8
        public var extensionID: UInt8?
        public var name: String
        public var length: Int
    }

    public init() {}

    /// Roaming features, as people usually name them.
    public var roamingStandards: [String] {
        var list: [String] = []
        if radioMeasurement { list.append("802.11k") }
        if mobilityDomain != nil || (rsn?.akmSuites.contains(where: \.isFastTransition) ?? false) { list.append("802.11r") }
        if bssTransition { list.append("802.11v") }
        return list
    }

    /// "WPA2, WPA3": the WPA versions offered.
    public var wpaVersions: [String] {
        var versions: [String] = []
        if wpa != nil { versions.append("WPA") }
        if let rsn {
            let akms = rsn.akmSuites
            if akms.contains(where: { $0.isPSK || $0 == .ieee8021X || $0 == .ft8021X }) { versions.append("WPA2") }
            if akms.contains(where: { $0.isSAE || $0.isWPA3Enterprise || $0 == .owe }) { versions.append("WPA3") }
            if versions.isEmpty || versions == ["WPA"] { versions.append("RSN") }
        }
        return versions
    }

    public func generation(on band: Band?) -> WiFiGeneration {
        if hasEHT { return .wifi7 }
        if hasHE { return band == .ghz6 ? .wifi6E : .wifi6 }
        if hasVHT { return .wifi5 }
        if hasHT { return .wifi4 }
        return .legacy
    }

    /// The highest PHY rate the access point can reach with its advertised streams at its operating width, in
    /// Mb/s (the figure routers print on the box). Assumes the client matches the access point.
    public func maxRate(on band: Band?, width: ChannelWidth) -> Double? {
        let streams = Double(spatialStreams ?? 1)
        let perStream: Double
        switch generation(on: band) {
        case .wifi7:
            perStream = [ChannelWidth.mhz20: 172.1, .mhz40: 344.1, .mhz80: 720.6, .mhz160: 1441.2, .mhz320: 2882.4][width] ?? 172.1
        case .wifi6, .wifi6E:
            perStream = [ChannelWidth.mhz20: 143.4, .mhz40: 286.8, .mhz80: 600.5, .mhz160: 1201.0][width] ?? 1201.0
        case .wifi5:
            perStream = [ChannelWidth.mhz20: 86.7, .mhz40: 200.0, .mhz80: 433.3, .mhz160: 866.7][width] ?? 866.7
        case .wifi4:
            let sgi = shortGuardInterval
            perStream = width >= .mhz40 ? (sgi ? 150 : 135) : (sgi ? 72.2 : 65)
            return perStream * min(streams, 4)
        case .legacy:
            return supportedRates.max()
        }
        return perStream * streams
    }
}

extension BeaconInfo {
    /// Decodes raw information element data (CoreWLAN's `informationElementData`).
    public static func decode(_ data: Data) -> BeaconInfo {
        decode(bytes: [UInt8](data))
    }

    public static func decode(bytes: [UInt8]) -> BeaconInfo {
        let reader = InformationElementReader(bytes: bytes)
        var info = BeaconInfo()
        info.isTruncated = reader.isTruncated
        info.elements = reader.elements.enumerated().map { index, element in
            ElementSummary(id: index, elementID: element.id, extensionID: element.extensionID, name: element.name, length: element.length)
        }

        for element in reader.elements {
            let body = element.body
            if let extensionID = element.extensionID {
                info.decodeExtension(extensionID, body: body)
                continue
            }
            switch element.id {
            case ElementID.ssid:
                info.decodeSSID(body)
            case ElementID.supportedRates, ElementID.extendedSupportedRates:
                info.decodeRates(body)
            case ElementID.dsParameterSet:
                if let channel = body.first { info.dsChannel = Int(channel) }
            case ElementID.tim:
                if body.count >= 2 { info.dtimPeriod = Int(body[1]) }
            case ElementID.country:
                info.decodeCountry(body)
            case ElementID.bssLoad:
                var cursor = ByteCursor(body)
                if let stations = cursor.u16() { info.stationCount = Int(stations) }
                if let utilization = cursor.u8() { info.channelUtilization = Double(utilization) / 255 }
            case ElementID.htCapabilities:
                info.decodeHTCapabilities(body)
            case ElementID.htOperation:
                info.decodeHTOperation(body)
            case ElementID.rsn:
                info.rsn = RSNInfo.parse(body)
            case ElementID.mobilityDomain:
                var cursor = ByteCursor(body)
                if let mdid = cursor.u16() { info.mobilityDomain = Int(mdid) }
                if let policy = cursor.u8() { info.fastTransitionOverDS = policy & 1 != 0 }
            case ElementID.rmEnabledCapabilities:
                info.radioMeasurement = true
                info.neighborReport = body.bit(1)
            case ElementID.multipleBSSID:
                info.multipleBSSID = true
            case ElementID.interworking:
                info.interworking = true
            case ElementID.extendedCapabilities:
                info.bssTransition = body.bit(19)
                if body.bit(31) { info.interworking = true }
            case ElementID.vhtCapabilities:
                info.decodeVHTCapabilities(body)
            case ElementID.vhtOperation:
                info.decodeVHTOperation(body)
            case ElementID.rsnExtension:
                break
            case ElementID.vendorSpecific:
                info.decodeVendor(body)
            default:
                break
            }
        }
        info.resolveWidth()
        return info
    }

    private mutating func decodeSSID(_ body: [UInt8]) {
        if body.isEmpty || body.allSatisfy({ $0 == 0 }) {
            isHidden = true
            ssid = nil
        } else {
            ssid = String(decoding: body, as: UTF8.self)
        }
    }

    private mutating func decodeRates(_ body: [UInt8]) {
        for byte in body {
            let value = byte & 0x7F
            let basic = byte & 0x80 != 0
            // BSS membership selectors (HT, VHT, SAE H2E, EPD, GLK, EHT) share the field.
            if basic && [127, 126, 123, 122, 121, 120].contains(value) {
                if value == 123 { requiresSAEH2E = true }
                continue
            }
            let rate = Double(value) / 2
            guard rate > 0 else { continue }
            if !supportedRates.contains(rate) { supportedRates.append(rate) }
            if basic && !basicRates.contains(rate) { basicRates.append(rate) }
        }
        supportedRates.sort()
        basicRates.sort()
    }

    private mutating func decodeCountry(_ body: [UInt8]) {
        guard body.count >= 2 else { return }
        let letters = body[0..<2]
        if letters.allSatisfy({ (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) }) {
            countryCode = String(decoding: letters, as: UTF8.self).uppercased()
        }
        if body.count >= 3 {
            switch body[2] {
            case 0x49: countryEnvironment = "Indoor"  // "I"
            case 0x4F: countryEnvironment = "Outdoor" // "O"
            case 0x20: countryEnvironment = "Any"     // " "
            default: countryEnvironment = nil
            }
        }
    }

    private mutating func decodeHTCapabilities(_ body: [UInt8]) {
        hasHT = true
        guard body.count >= 7 else { return }
        let capabilities = UInt16(body[0]) | UInt16(body[1]) << 8
        supports40MHz = capabilities & (1 << 1) != 0
        if capabilities & (1 << 5) != 0 || capabilities & (1 << 6) != 0 { shortGuardInterval = true }
        // Supported MCS set starts at byte 3; the first four bytes are the receive bitmask for streams 1 to 4.
        let mcs = body[3..<min(7, body.count)]
        let streams = mcs.filter { $0 != 0 }.count
        if streams > 0 { spatialStreams = max(spatialStreams ?? 0, streams) }
    }

    private mutating func decodeHTOperation(_ body: [UInt8]) {
        guard body.count >= 2 else { return }
        htPrimaryChannel = Int(body[0])
        let offset = body[1] & 0x03
        htSecondaryOffset = offset == 1 ? 1 : offset == 3 ? -1 : 0
        let anyWidth = body[1] & 0x04 != 0
        if !anyWidth { htSecondaryOffset = 0 }
    }

    private mutating func decodeVHTCapabilities(_ body: [UInt8]) {
        hasVHT = true
        guard body.count >= 6 else { return }
        let info = UInt32(body[0]) | UInt32(body[1]) << 8 | UInt32(body[2]) << 16 | UInt32(body[3]) << 24
        let widthSet = (info >> 2) & 0x3
        if widthSet >= 1 { supports160MHz = true }
        if info & (1 << 5) != 0 || info & (1 << 6) != 0 { shortGuardInterval = true }
        if info & (1 << 11) != 0 { suBeamformer = true }
        if info & (1 << 19) != 0 { muBeamformer = true }
        let map = UInt16(body[4]) | UInt16(body[5]) << 8
        spatialStreams = max(spatialStreams ?? 0, Self.streams(inMCSMap: map))
    }

    private mutating func decodeVHTOperation(_ body: [UInt8]) {
        guard body.count >= 3 else { return }
        vhtWidth = Int(body[0])
        vhtSegment0 = Int(body[1])
        vhtSegment1 = Int(body[2])
    }

    private mutating func decodeExtension(_ id: UInt8, body: [UInt8]) {
        switch id {
        case ElementID.extHECapabilities:
            hasHE = true
            // HE MAC (6 bytes), HE PHY (11 bytes), then the receive HE-MCS map for widths up to 80 MHz.
            guard body.count >= 19 else { return }
            if body[0] & (1 << 2) != 0 || body[0] & (1 << 1) != 0 { targetWakeTime = true }
            let phyWidthSet = body[6] >> 1
            if phyWidthSet & 0b0110 != 0 { supports160MHz = supports160MHz || phyWidthSet & 0b0100 != 0 }
            if phyWidthSet & 0b0011 != 0 { supports40MHz = true }
            let map = UInt16(body[17]) | UInt16(body[18]) << 8
            spatialStreams = max(spatialStreams ?? 0, Self.streams(inMCSMap: map))
        case ElementID.extHEOperation:
            hasHE = true
            decodeHEOperation(body)
        case ElementID.extEHTCapabilities:
            hasEHT = true
        case ElementID.extEHTOperation:
            hasEHT = true
            decodeEHTOperation(body)
        default:
            break
        }
    }

    private mutating func decodeHEOperation(_ body: [UInt8]) {
        var cursor = ByteCursor(body)
        guard let p0 = cursor.u8(), let p1 = cursor.u8(), let p2 = cursor.u8() else { return }
        let parameters = UInt32(p0) | UInt32(p1) << 8 | UInt32(p2) << 16
        if parameters & (1 << 3) != 0 { targetWakeTime = true }
        if let color = cursor.u8() {
            bssColor = color & (1 << 7) != 0 ? nil : Int(color & 0x3F)
        }
        _ = cursor.take(2) // Basic HE-MCS and NSS set.
        if parameters & (1 << 14) != 0, let vht = cursor.take(3) {
            if vhtWidth == nil {
                vhtWidth = Int(vht[0])
                vhtSegment0 = Int(vht[1])
                vhtSegment1 = Int(vht[2])
            }
        }
        if parameters & (1 << 15) != 0 { _ = cursor.u8() }
        if parameters & (1 << 17) != 0, let six = cursor.take(5) {
            sixGHzPrimary = Int(six[0])
            let control = six[1]
            sixGHzWidth = Int(control & 0x03)
            sixGHzSegment0 = Int(six[2])
            sixGHzSegment1 = Int(six[3])
            switch (control >> 3) & 0x07 {
            case 0: sixGHzPowerType = "Indoor"
            case 1: sixGHzPowerType = "Standard power"
            case 2: sixGHzPowerType = "Very low power"
            default: sixGHzPowerType = nil
            }
        }
    }

    private mutating func decodeEHTOperation(_ body: [UInt8]) {
        var cursor = ByteCursor(body)
        guard let parameters = cursor.u8() else { return }
        _ = cursor.take(4) // Basic EHT-MCS and NSS set.
        guard parameters & 1 != 0, let control = cursor.u8(), let ccfs0 = cursor.u8(), let ccfs1 = cursor.u8() else { return }
        ehtWidth = Int(control & 0x07)
        ehtSegment0 = Int(ccfs0)
        ehtSegment1 = Int(ccfs1)
    }

    private mutating func decodeVendor(_ body: [UInt8]) {
        guard body.count >= 4 else { return }
        let oui = Array(body[0..<3])
        let type = body[3]
        if oui == [0x00, 0x50, 0xF2] {
            switch type {
            case 1: wpa = RSNInfo.parse(Array(body.dropFirst(4)))
            case 2: wmm = true
            case 4: wps = true
            default: break
            }
        } else if oui == [0x50, 0x6F, 0x9A] {
            if type == 16 { hotspot20 = true }
            if type == 28 { oweTransition = true }
        }
    }

    /// Works out the operating width and centre channel from HT, VHT, HE (6 GHz) and EHT operation, widest
    /// last so that it wins.
    private mutating func resolveWidth() {
        if htPrimaryChannel != nil || hasHT {
            operatingWidth = htSecondaryOffset == 0 ? .mhz20 : .mhz40
            if let primary = htPrimaryChannel ?? dsChannel {
                centerChannel = primary + 2 * htSecondaryOffset
            }
        }
        if let vhtWidth, let s0 = vhtSegment0 {
            let s1 = vhtSegment1 ?? 0
            switch vhtWidth {
            case 1:
                if s1 == 0 {
                    operatingWidth = .mhz80; centerChannel = s0
                } else if abs(s1 - s0) == 8 {
                    operatingWidth = .mhz160; centerChannel = s1
                } else {
                    operatingWidth = .mhz160; centerChannel = s0; isEightyPlusEighty = true
                }
            case 2:
                operatingWidth = .mhz160; centerChannel = s0
            case 3:
                operatingWidth = .mhz160; centerChannel = s0; isEightyPlusEighty = true
            default:
                break
            }
        }
        if let sixGHzWidth, let s0 = sixGHzSegment0 {
            let s1 = sixGHzSegment1 ?? 0
            switch sixGHzWidth {
            case 0: operatingWidth = .mhz20; centerChannel = sixGHzPrimary ?? s0
            case 1: operatingWidth = .mhz40; centerChannel = s0
            case 2: operatingWidth = .mhz80; centerChannel = s0
            default:
                if s1 != 0 && abs(s1 - s0) == 8 {
                    operatingWidth = .mhz160; centerChannel = s1
                } else {
                    operatingWidth = .mhz160; centerChannel = s0; isEightyPlusEighty = s1 != 0
                }
            }
            if dsChannel == nil, let sixGHzPrimary { dsChannel = sixGHzPrimary }
        }
        if let ehtWidth, let s0 = ehtSegment0 {
            let s1 = ehtSegment1 ?? 0
            switch ehtWidth {
            case 4: operatingWidth = .mhz320; centerChannel = s1 != 0 ? s1 : s0
            case 3: operatingWidth = .mhz160; centerChannel = s1 != 0 ? s1 : s0
            case 2: operatingWidth = .mhz80; centerChannel = s0
            default: break
            }
        }
    }

    /// Counts streams in a VHT or HE MCS map: two bits per stream, 3 meaning not supported.
    static func streams(inMCSMap map: UInt16) -> Int {
        var count = 0
        for stream in 0..<8 where (map >> (stream * 2)) & 0x3 != 0x3 {
            count = stream + 1
        }
        return count
    }
}

/// The raw operation fields the width resolution reads (VHT, HE 6 GHz and EHT operation).
public struct OperationFields: Sendable, Hashable, Codable {
    var vhtWidth: Int?
    var vhtSegment0: Int?
    var vhtSegment1: Int?
    var sixGHzPrimary: Int?
    var sixGHzWidth: Int?
    var sixGHzSegment0: Int?
    var sixGHzSegment1: Int?
    var ehtWidth: Int?
    var ehtSegment0: Int?
    var ehtSegment1: Int?
}

private extension BeaconInfo {
    var vhtWidth: Int? { get { operation.vhtWidth } set { operation.vhtWidth = newValue } }
    var vhtSegment0: Int? { get { operation.vhtSegment0 } set { operation.vhtSegment0 = newValue } }
    var vhtSegment1: Int? { get { operation.vhtSegment1 } set { operation.vhtSegment1 = newValue } }
    var sixGHzPrimary: Int? { get { operation.sixGHzPrimary } set { operation.sixGHzPrimary = newValue } }
    var sixGHzWidth: Int? { get { operation.sixGHzWidth } set { operation.sixGHzWidth = newValue } }
    var sixGHzSegment0: Int? { get { operation.sixGHzSegment0 } set { operation.sixGHzSegment0 = newValue } }
    var sixGHzSegment1: Int? { get { operation.sixGHzSegment1 } set { operation.sixGHzSegment1 = newValue } }
    var ehtWidth: Int? { get { operation.ehtWidth } set { operation.ehtWidth = newValue } }
    var ehtSegment0: Int? { get { operation.ehtSegment0 } set { operation.ehtSegment0 = newValue } }
    var ehtSegment1: Int? { get { operation.ehtSegment1 } set { operation.ehtSegment1 = newValue } }
}
