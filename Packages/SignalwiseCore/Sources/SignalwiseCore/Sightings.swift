import Foundation

/// One network as a single scan saw it: what CoreWLAN reports, before Signalwise decodes anything. This is
/// also the recorded fixture format, so it only holds plain values.
public struct Sighting: Codable, Sendable, Hashable {
    /// The network name, or nil when it is hidden or macOS withholds it (no Location permission).
    public var ssid: String?
    /// The access point's address ("BSSID"), nil without Location permission.
    public var bssid: String?
    public var rssi: Int
    /// Noise floor in dBm; nil when the scan doesn't report it.
    public var noise: Int?
    public var band: Band
    public var channel: Int
    public var width: ChannelWidth
    public var beaconInterval: Int?
    public var countryCode: String?
    /// The beacon's information elements, nil without Location permission.
    public var informationElements: Data?
    /// Security CoreWLAN says the network supports, used when there is no beacon to decode.
    public var securityHints: [SecurityKind]?
    /// Generations CoreWLAN says the network supports, used when there is no beacon to decode.
    public var generationHints: [WiFiGeneration]?
    public var isIBSS: Bool

    public init(
        ssid: String?, bssid: String?, rssi: Int, noise: Int?, band: Band, channel: Int, width: ChannelWidth,
        beaconInterval: Int? = 100, countryCode: String? = nil, informationElements: Data? = nil,
        securityHints: [SecurityKind]? = nil, generationHints: [WiFiGeneration]? = nil, isIBSS: Bool = false
    ) {
        self.ssid = ssid
        self.bssid = bssid
        self.rssi = rssi
        self.noise = noise
        self.band = band
        self.channel = channel
        self.width = width
        self.beaconInterval = beaconInterval
        self.countryCode = countryCode
        self.informationElements = informationElements
        self.securityHints = securityHints
        self.generationHints = generationHints
        self.isIBSS = isIBSS
    }
}

/// The Mac's own Wi-Fi connection, read from the interface (not from a scan).
public struct ConnectionInfo: Codable, Sendable, Hashable {
    public var interfaceName: String
    public var isPoweredOn: Bool
    public var isAssociated: Bool
    public var ssid: String?
    public var bssid: String?
    public var rssi: Int
    public var noise: Int
    /// Transmit rate in Mb/s.
    public var transmitRate: Double
    public var band: Band?
    public var channel: Int?
    public var width: ChannelWidth?
    public var security: SecurityKind?
    public var generation: WiFiGeneration?
    public var countryCode: String?
    /// Whether this Mac's Wi-Fi hardware can use 6 GHz.
    public var supportsSixGHz: Bool

    public init(
        interfaceName: String, isPoweredOn: Bool, isAssociated: Bool, ssid: String?, bssid: String?, rssi: Int,
        noise: Int, transmitRate: Double, band: Band?, channel: Int?, width: ChannelWidth?, security: SecurityKind?,
        generation: WiFiGeneration?, countryCode: String?, supportsSixGHz: Bool
    ) {
        self.interfaceName = interfaceName
        self.isPoweredOn = isPoweredOn
        self.isAssociated = isAssociated
        self.ssid = ssid
        self.bssid = bssid
        self.rssi = rssi
        self.noise = noise
        self.transmitRate = transmitRate
        self.band = band
        self.channel = channel
        self.width = width
        self.security = security
        self.generation = generation
        self.countryCode = countryCode
        self.supportsSixGHz = supportsSixGHz
    }

    /// Signal-to-noise ratio in dB.
    public var snr: Int? { isAssociated && noise < 0 && rssi < 0 ? rssi - noise : nil }

    public var placement: ChannelPlacement? {
        guard let band, let channel, let width else { return nil }
        return ChannelPlacement(band: band, primary: channel, width: width)
    }
}

/// One complete scan: every network seen, the connection at that moment, and whether macOS revealed names.
public struct ScanFrame: Codable, Sendable, Hashable {
    /// Seconds since the start of the recording (0 for a live scan).
    public var offset: TimeInterval
    public var connection: ConnectionInfo?
    public var observations: [Sighting]
    /// Whether macOS revealed names, addresses and beacons (Location permission was granted).
    public var namesRevealed: Bool

    public init(offset: TimeInterval = 0, connection: ConnectionInfo?, observations: [Sighting], namesRevealed: Bool) {
        self.offset = offset
        self.connection = connection
        self.observations = observations
        self.namesRevealed = namesRevealed
    }
}
