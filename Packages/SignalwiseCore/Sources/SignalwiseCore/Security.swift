import Foundation

/// A network's security, simplified to what people choose between in a router's settings.
public enum SecurityKind: String, Codable, Sendable, CaseIterable, Comparable {
    case open
    case wep
    case wpa
    case wpaWpa2
    case wpa2Personal
    case wpa2WPA3Personal
    case wpa3Personal
    case owe
    case wpa2Enterprise
    case wpa3Enterprise
    case unknown

    public var name: String {
        switch self {
        case .open: "Open"
        case .wep: "WEP"
        case .wpa: "WPA"
        case .wpaWpa2: "WPA/WPA2"
        case .wpa2Personal: "WPA2"
        case .wpa2WPA3Personal: "WPA2/WPA3"
        case .wpa3Personal: "WPA3"
        case .owe: "Enhanced Open"
        case .wpa2Enterprise: "WPA2 Enterprise"
        case .wpa3Enterprise: "WPA3 Enterprise"
        case .unknown: "Unknown"
        }
    }

    /// How safe it is today, from 0 (no protection or broken) to 3 (current best practice).
    public var strength: Int {
        switch self {
        case .open, .wep, .unknown: 0
        case .wpa, .wpaWpa2: 1
        case .wpa2Personal, .wpa2Enterprise, .owe: 2
        case .wpa2WPA3Personal, .wpa3Personal, .wpa3Enterprise: 3
        }
    }

    /// Whether anyone nearby can read the traffic or easily break in.
    public var isWeak: Bool { strength <= 1 && self != .unknown }

    public static func < (lhs: SecurityKind, rhs: SecurityKind) -> Bool {
        (lhs.strength, lhs.rawValue) < (rhs.strength, rhs.rawValue)
    }
}

/// A cipher suite from an RSN or WPA element.
public enum CipherSuite: Sendable, Hashable, Codable {
    case wep40, tkip, ccmp128, wep104, bipCMAC128, gcmp128, gcmp256, ccmp256, bipGMAC128, bipGMAC256, bipCMAC256
    case groupAddressedNotAllowed
    case other(oui: String, type: UInt8)

    init(oui: [UInt8], type: UInt8) {
        let ieee: [UInt8] = [0x00, 0x0F, 0xAC]
        let wpa: [UInt8] = [0x00, 0x50, 0xF2]
        guard oui == ieee || oui == wpa else {
            self = .other(oui: oui.map { String(format: "%02X", $0) }.joined(separator: ":"), type: type)
            return
        }
        switch type {
        case 1: self = .wep40
        case 2: self = .tkip
        case 4: self = .ccmp128
        case 5: self = .wep104
        case 6: self = .bipCMAC128
        case 7: self = .groupAddressedNotAllowed
        case 8: self = .gcmp128
        case 9: self = .gcmp256
        case 10: self = .ccmp256
        case 11: self = .bipGMAC128
        case 12: self = .bipGMAC256
        case 13: self = .bipCMAC256
        default: self = .other(oui: oui.map { String(format: "%02X", $0) }.joined(separator: ":"), type: type)
        }
    }

    public var name: String {
        switch self {
        case .wep40: "WEP-40"
        case .tkip: "TKIP"
        case .ccmp128: "CCMP (AES)"
        case .wep104: "WEP-104"
        case .bipCMAC128: "BIP-CMAC-128"
        case .gcmp128: "GCMP-128"
        case .gcmp256: "GCMP-256"
        case .ccmp256: "CCMP-256"
        case .bipGMAC128: "BIP-GMAC-128"
        case .bipGMAC256: "BIP-GMAC-256"
        case .bipCMAC256: "BIP-CMAC-256"
        case .groupAddressedNotAllowed: "No group traffic"
        case let .other(oui, type): "\(oui) type \(type)"
        }
    }
}

/// An authentication and key management suite (how devices prove they know the password or account).
public enum AKMSuite: Sendable, Hashable, Codable {
    case ieee8021X, psk, ft8021X, ftPSK, ieee8021XSHA256, pskSHA256, sae, ftSAE, suiteB, suiteB192, ft8021XSHA384
    case owe, saeExtKey, ftSAEExtKey, fils
    case other(oui: String, type: UInt8)

    init(oui: [UInt8], type: UInt8) {
        let ieee: [UInt8] = [0x00, 0x0F, 0xAC]
        let wpa: [UInt8] = [0x00, 0x50, 0xF2]
        guard oui == ieee || oui == wpa else {
            self = .other(oui: oui.map { String(format: "%02X", $0) }.joined(separator: ":"), type: type)
            return
        }
        switch type {
        case 1: self = .ieee8021X
        case 2: self = .psk
        case 3: self = .ft8021X
        case 4: self = .ftPSK
        case 5: self = .ieee8021XSHA256
        case 6: self = .pskSHA256
        case 8: self = .sae
        case 9: self = .ftSAE
        case 11: self = .suiteB
        case 12: self = .suiteB192
        case 13: self = .ft8021XSHA384
        case 14, 15, 16, 17: self = .fils
        case 18: self = .owe
        case 24: self = .saeExtKey
        case 25: self = .ftSAEExtKey
        default: self = .other(oui: oui.map { String(format: "%02X", $0) }.joined(separator: ":"), type: type)
        }
    }

    public var name: String {
        switch self {
        case .ieee8021X: "802.1X"
        case .psk: "PSK"
        case .ft8021X: "FT-802.1X"
        case .ftPSK: "FT-PSK"
        case .ieee8021XSHA256: "802.1X-SHA256"
        case .pskSHA256: "PSK-SHA256"
        case .sae: "SAE"
        case .ftSAE: "FT-SAE"
        case .suiteB: "Suite B"
        case .suiteB192: "Suite B 192-bit"
        case .ft8021XSHA384: "FT-802.1X-SHA384"
        case .owe: "OWE"
        case .saeExtKey: "SAE-EXT-KEY"
        case .ftSAEExtKey: "FT-SAE-EXT-KEY"
        case .fils: "FILS"
        case let .other(oui, type): "\(oui) type \(type)"
        }
    }

    var isEnterprise: Bool {
        switch self {
        case .ieee8021X, .ft8021X, .ieee8021XSHA256, .suiteB, .suiteB192, .ft8021XSHA384, .fils: true
        default: false
        }
    }

    var isWPA3Enterprise: Bool {
        switch self {
        case .suiteB192, .ft8021XSHA384, .ieee8021XSHA256: true
        default: false
        }
    }

    var isSAE: Bool {
        switch self {
        case .sae, .ftSAE, .saeExtKey, .ftSAEExtKey: true
        default: false
        }
    }

    var isPSK: Bool {
        switch self {
        case .psk, .ftPSK, .pskSHA256: true
        default: false
        }
    }

    /// Whether this suite does fast roaming (802.11r).
    var isFastTransition: Bool {
        switch self {
        case .ft8021X, .ftPSK, .ftSAE, .ft8021XSHA384, .ftSAEExtKey: true
        default: false
        }
    }
}

/// The contents of an RSN element (WPA2 and WPA3) or the older WPA vendor element.
public struct RSNInfo: Sendable, Hashable, Codable {
    public var version: Int
    public var groupCipher: CipherSuite?
    public var pairwiseCiphers: [CipherSuite]
    public var akmSuites: [AKMSuite]
    /// Management frame protection (802.11w): required, or offered.
    public var mfpRequired: Bool
    public var mfpCapable: Bool

    /// Parses the body of an RSN element (ID 48), or a WPA vendor element's body after its 4-byte header.
    static func parse(_ body: [UInt8]) -> RSNInfo? {
        var cursor = ByteCursor(body)
        guard let version = cursor.u16() else { return nil }
        var info = RSNInfo(version: Int(version), groupCipher: nil, pairwiseCiphers: [], akmSuites: [], mfpRequired: false, mfpCapable: false)
        // Every field after the version is optional; defaults (CCMP, 802.1X) apply when absent.
        guard let group = cursor.take(4) else {
            info.groupCipher = .ccmp128
            info.pairwiseCiphers = [.ccmp128]
            info.akmSuites = [.ieee8021X]
            return info
        }
        info.groupCipher = CipherSuite(oui: Array(group[0..<3]), type: group[3])
        if let count = cursor.u16() {
            for _ in 0..<Int(count) {
                guard let suite = cursor.take(4) else { break }
                info.pairwiseCiphers.append(CipherSuite(oui: Array(suite[0..<3]), type: suite[3]))
            }
        }
        if let count = cursor.u16() {
            for _ in 0..<Int(count) {
                guard let suite = cursor.take(4) else { break }
                info.akmSuites.append(AKMSuite(oui: Array(suite[0..<3]), type: suite[3]))
            }
        }
        if let capabilities = cursor.u16() {
            info.mfpRequired = capabilities & (1 << 6) != 0
            info.mfpCapable = capabilities & (1 << 7) != 0
        }
        return info
    }
}

extension SecurityKind {
    /// Security from the beacon's RSN and WPA elements. `privacy` is the capability field's privacy bit when
    /// known (CoreWLAN only exposes it through `supportsSecurity(.WEP)`).
    static func from(rsn: RSNInfo?, wpa: RSNInfo?, oweTransition: Bool, privacy: Bool?) -> SecurityKind {
        if let rsn {
            let akms = rsn.akmSuites
            if akms.contains(where: \.isEnterprise) {
                if akms.contains(where: \.isWPA3Enterprise), !akms.contains(.ieee8021X), !akms.contains(.ft8021X) {
                    return .wpa3Enterprise
                }
                return .wpa2Enterprise
            }
            if akms.contains(.owe) { return .owe }
            let sae = akms.contains(where: \.isSAE)
            let psk = akms.contains(where: \.isPSK)
            if sae && psk { return .wpa2WPA3Personal }
            if sae { return .wpa3Personal }
            if psk { return wpa != nil ? .wpaWpa2 : .wpa2Personal }
            return .unknown
        }
        if wpa != nil { return .wpa }
        if oweTransition { return .open }
        if privacy == true { return .wep }
        if privacy == false { return .open }
        // No RSN or WPA element and no privacy bit to go on: an open network.
        return .open
    }
}
