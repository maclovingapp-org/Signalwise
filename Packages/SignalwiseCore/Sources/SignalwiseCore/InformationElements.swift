import Foundation

/// One 802.11 information element from a beacon or probe response: an ID, an optional extension ID
/// (for element 255) and its body.
public struct InformationElement: Sendable, Hashable, Codable {
    public var id: UInt8
    /// For element 255 (Element ID Extension), the first body byte; the body then excludes it.
    public var extensionID: UInt8?
    public var body: [UInt8]

    public init(id: UInt8, extensionID: UInt8? = nil, body: [UInt8]) {
        self.id = id
        self.extensionID = extensionID
        self.body = body
    }

    /// For vendor elements (221), the OUI and type, e.g. "00:50:F2 type 2".
    public var vendorOUI: [UInt8]? {
        guard id == ElementID.vendorSpecific, body.count >= 3 else { return nil }
        return Array(body[0..<3])
    }

    public var name: String { ElementID.name(id: id, extensionID: extensionID, vendorBody: id == ElementID.vendorSpecific ? body : nil) }

    /// The length on the air (the body plus the extension byte, if any).
    public var length: Int { body.count + (extensionID == nil ? 0 : 1) }
}

/// Element IDs Signalwise decodes (IEEE 802.11-2020 and 802.11be).
public enum ElementID {
    public static let ssid: UInt8 = 0
    public static let supportedRates: UInt8 = 1
    public static let dsParameterSet: UInt8 = 3
    public static let tim: UInt8 = 5
    public static let country: UInt8 = 7
    public static let bssLoad: UInt8 = 11
    public static let powerConstraint: UInt8 = 32
    public static let tpcReport: UInt8 = 35
    public static let erp: UInt8 = 42
    public static let htCapabilities: UInt8 = 45
    public static let rsn: UInt8 = 48
    public static let extendedSupportedRates: UInt8 = 50
    public static let mobilityDomain: UInt8 = 54
    public static let htOperation: UInt8 = 61
    public static let rmEnabledCapabilities: UInt8 = 70
    public static let multipleBSSID: UInt8 = 71
    public static let interworking: UInt8 = 107
    public static let advertisementProtocol: UInt8 = 108
    public static let extendedCapabilities: UInt8 = 127
    public static let vhtCapabilities: UInt8 = 191
    public static let vhtOperation: UInt8 = 192
    public static let transmitPowerEnvelope: UInt8 = 195
    public static let reducedNeighborReport: UInt8 = 201
    public static let vendorSpecific: UInt8 = 221
    public static let rsnExtension: UInt8 = 244
    public static let extensionElement: UInt8 = 255

    // Extension IDs (element 255).
    public static let extHECapabilities: UInt8 = 35
    public static let extHEOperation: UInt8 = 36
    public static let extMUEDCA: UInt8 = 38
    public static let extSpatialReuse: UInt8 = 39
    public static let extHE6GHzBandCapabilities: UInt8 = 59
    public static let extEHTOperation: UInt8 = 106
    public static let extMultiLink: UInt8 = 107
    public static let extEHTCapabilities: UInt8 = 108

    static func name(id: UInt8, extensionID: UInt8?, vendorBody: [UInt8]?) -> String {
        if let extensionID {
            switch extensionID {
            case extHECapabilities: return "HE Capabilities"
            case extHEOperation: return "HE Operation"
            case extMUEDCA: return "MU EDCA Parameter Set"
            case extSpatialReuse: return "Spatial Reuse Parameter Set"
            case extHE6GHzBandCapabilities: return "HE 6 GHz Band Capabilities"
            case extEHTOperation: return "EHT Operation"
            case extMultiLink: return "Multi-Link"
            case extEHTCapabilities: return "EHT Capabilities"
            default: return "Extension \(extensionID)"
            }
        }
        if let body = vendorBody, body.count >= 4 {
            let oui = body[0..<3].map { String(format: "%02X", $0) }.joined(separator: ":")
            switch (oui, body[3]) {
            case ("00:50:F2", 1): return "WPA (vendor)"
            case ("00:50:F2", 2): return "WMM (vendor)"
            case ("00:50:F2", 4): return "WPS (vendor)"
            case ("50:6F:9A", 9): return "Wi-Fi Direct (vendor)"
            case ("50:6F:9A", 16): return "Hotspot 2.0 (vendor)"
            case ("50:6F:9A", 28): return "OWE Transition (vendor)"
            default: return "Vendor \(oui)"
            }
        }
        switch id {
        case ssid: return "SSID"
        case supportedRates: return "Supported Rates"
        case dsParameterSet: return "DS Parameter Set"
        case tim: return "Traffic Indication Map"
        case country: return "Country"
        case bssLoad: return "BSS Load"
        case powerConstraint: return "Power Constraint"
        case tpcReport: return "TPC Report"
        case erp: return "ERP Information"
        case htCapabilities: return "HT Capabilities"
        case rsn: return "RSN"
        case extendedSupportedRates: return "Extended Supported Rates"
        case mobilityDomain: return "Mobility Domain"
        case htOperation: return "HT Operation"
        case rmEnabledCapabilities: return "RM Enabled Capabilities"
        case multipleBSSID: return "Multiple BSSID"
        case interworking: return "Interworking"
        case advertisementProtocol: return "Advertisement Protocol"
        case extendedCapabilities: return "Extended Capabilities"
        case vhtCapabilities: return "VHT Capabilities"
        case vhtOperation: return "VHT Operation"
        case transmitPowerEnvelope: return "Transmit Power Envelope"
        case reducedNeighborReport: return "Reduced Neighbor Report"
        case rsnExtension: return "RSN Extension"
        case vendorSpecific: return "Vendor Specific"
        default: return "Element \(id)"
        }
    }
}

/// Splits raw information element data into elements. Truncated or malformed data never crashes: parsing
/// stops at the first element that runs past the end, and `isTruncated` says so.
public struct InformationElementReader: Sendable {
    public private(set) var elements: [InformationElement] = []
    public private(set) var isTruncated = false

    public init(_ data: Data) {
        self.init(bytes: [UInt8](data))
    }

    public init(bytes: [UInt8]) {
        var index = 0
        while index < bytes.count {
            guard index + 2 <= bytes.count else { isTruncated = true; break }
            let id = bytes[index]
            let length = Int(bytes[index + 1])
            let start = index + 2
            guard start + length <= bytes.count else { isTruncated = true; break }
            var body = Array(bytes[start..<(start + length)])
            var extensionID: UInt8?
            if id == ElementID.extensionElement {
                if body.isEmpty { index = start + length; continue }
                extensionID = body.removeFirst()
            }
            elements.append(InformationElement(id: id, extensionID: extensionID, body: body))
            index = start + length
        }
    }

    public func first(_ id: UInt8) -> InformationElement? {
        elements.first { $0.id == id && $0.extensionID == nil }
    }

    public func firstExtension(_ extensionID: UInt8) -> InformationElement? {
        elements.first { $0.id == ElementID.extensionElement && $0.extensionID == extensionID }
    }

    public func vendor(oui: [UInt8], type: UInt8) -> InformationElement? {
        elements.first { $0.id == ElementID.vendorSpecific && $0.body.count >= 4 && Array($0.body[0..<3]) == oui && $0.body[3] == type }
    }
}

/// Little-endian reads that return nil instead of trapping when the data is short.
struct ByteCursor {
    let bytes: [UInt8]
    var offset: Int

    init(_ bytes: [UInt8], offset: Int = 0) {
        self.bytes = bytes
        self.offset = offset
    }

    var remaining: Int { bytes.count - offset }

    mutating func u8() -> UInt8? {
        guard offset < bytes.count else { return nil }
        defer { offset += 1 }
        return bytes[offset]
    }

    mutating func u16() -> UInt16? {
        guard offset + 2 <= bytes.count else { return nil }
        defer { offset += 2 }
        return UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
    }

    mutating func take(_ count: Int) -> [UInt8]? {
        guard count >= 0, offset + count <= bytes.count else { return nil }
        defer { offset += count }
        return Array(bytes[offset..<(offset + count)])
    }
}

extension Array where Element == UInt8 {
    func bit(_ index: Int) -> Bool {
        let byte = index / 8
        guard byte < count else { return false }
        return self[byte] & (1 << UInt8(index % 8)) != 0
    }
}
