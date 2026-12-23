import CoreWLAN
import Foundation
import SignalwiseCore

/// Where scans come from: the Mac's Wi-Fi (CoreWLAN) or, in Debug builds, a recorded fixture.
protocol ScanSource: Sendable {
    var label: String { get }
    /// Runs one scan. Slow (several seconds on real hardware), so it runs off the main actor.
    func scan() async throws -> ScanFrame
    /// The connection right now, without scanning (cheap).
    func connection() async -> ConnectionInfo?
}

enum ScanError: LocalizedError, Equatable {
    case noInterface
    case poweredOff
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .noInterface: "This Mac has no Wi-Fi hardware that Signalwise can read."
        case .poweredOff: "Wi-Fi is off."
        case let .failed(reason): reason
        }
    }
}

/// Reads the Mac's Wi-Fi with CoreWLAN. All CoreWLAN calls happen on one serial queue, because scanning
/// blocks for seconds and CoreWLAN objects aren't thread-safe. It only reads: it never joins, changes or
/// tests a network.
final class CoreWLANSource: ScanSource, @unchecked Sendable {
    let label = "This Mac's Wi-Fi"
    private let queue = DispatchQueue(label: "com.macloving.signalwise.corewlan", qos: .utility)
    private let namesRevealed: @Sendable () -> Bool

    /// `namesRevealed` reports whether Location access is granted (read on the main actor by the caller).
    init(namesRevealed: @escaping @Sendable () -> Bool) {
        self.namesRevealed = namesRevealed
    }

    func scan() async throws -> ScanFrame {
        let revealed = namesRevealed()
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try Self.performScan(namesRevealed: revealed) })
            }
        }
    }

    func connection() async -> ConnectionInfo? {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: CWWiFiClient.shared().interface().map(Self.connectionInfo))
            }
        }
    }

    private static func performScan(namesRevealed: Bool) throws -> ScanFrame {
        guard let interface = CWWiFiClient.shared().interface() else { throw ScanError.noInterface }
        let connection = connectionInfo(interface)
        guard interface.powerOn() else {
            return ScanFrame(connection: connection, observations: [], namesRevealed: namesRevealed)
        }
        let networks: Set<CWNetwork>
        do {
            networks = try interface.scanForNetworks(withSSID: nil)
        } catch {
            // Busy radios fail now and then; the system's cache is still a real, recent scan.
            if let cached = interface.cachedScanResults(), !cached.isEmpty {
                networks = cached
            } else {
                throw ScanError.failed("The scan didn't finish: \((error as NSError).localizedDescription)")
            }
        }
        let observations = networks.compactMap(observation)
        // macOS withholds addresses without Location access, whatever the permission state says.
        let revealed = namesRevealed && observations.contains { $0.bssid != nil }
        return ScanFrame(connection: connection, observations: observations, namesRevealed: revealed || (namesRevealed && observations.isEmpty))
    }

    private static func observation(_ network: CWNetwork) -> Sighting? {
        guard let channel = network.wlanChannel, let band = band(channel.channelBand) else { return nil }
        let securities: [(CWSecurity, SecurityKind)] = [
            (.none, .open), (.WEP, .wep), (.dynamicWEP, .wep), (.wpaPersonal, .wpa), (.wpaPersonalMixed, .wpaWpa2),
            (.wpa2Personal, .wpa2Personal), (.wpa3Transition, .wpa2WPA3Personal), (.wpa3Personal, .wpa3Personal),
            (.OWE, .owe), (.wpaEnterprise, .wpa2Enterprise), (.wpa2Enterprise, .wpa2Enterprise), (.wpa3Enterprise, .wpa3Enterprise),
        ]
        let hints = securities.filter { network.supportsSecurity($0.0) }.map(\.1)
        let phys: [(CWPHYMode, WiFiGeneration)] = [(.mode11n, .wifi4), (.mode11ac, .wifi5), (.mode11ax, .wifi6), (.mode11be, .wifi7)]
        let generations = phys.filter { network.supportsPHYMode($0.0) }.map(\.1)
        return Sighting(
            ssid: network.ssid,
            bssid: network.bssid?.lowercased(),
            rssi: network.rssiValue,
            noise: network.noiseMeasurement < 0 ? network.noiseMeasurement : nil,
            band: band,
            channel: channel.channelNumber,
            width: width(channel.channelWidth),
            beaconInterval: network.beaconInterval > 0 ? network.beaconInterval : nil,
            countryCode: network.countryCode,
            informationElements: network.informationElementData,
            securityHints: hints.isEmpty ? nil : hints,
            generationHints: generations.isEmpty ? nil : generations,
            isIBSS: network.ibss
        )
    }

    static func connectionInfo(_ interface: CWInterface) -> ConnectionInfo {
        let channel = interface.wlanChannel()
        let rssi = interface.rssiValue()
        let associated = interface.powerOn() && channel != nil && rssi != 0
        let supports6 = interface.supportedWLANChannels()?.contains { $0.channelBand == .band6GHz } ?? false
        return ConnectionInfo(
            interfaceName: interface.interfaceName ?? "en0",
            isPoweredOn: interface.powerOn(),
            isAssociated: associated,
            ssid: interface.ssid(),
            bssid: interface.bssid()?.lowercased(),
            rssi: rssi,
            noise: interface.noiseMeasurement(),
            transmitRate: interface.transmitRate(),
            band: channel.flatMap { band($0.channelBand) },
            channel: channel?.channelNumber,
            width: channel.map { width($0.channelWidth) },
            security: security(interface.security()),
            generation: generation(interface.activePHYMode()),
            countryCode: interface.countryCode(),
            supportsSixGHz: supports6
        )
    }

    static func band(_ band: CWChannelBand) -> Band? {
        switch band {
        case .band2GHz: .ghz2_4
        case .band5GHz: .ghz5
        case .band6GHz: .ghz6
        default: nil
        }
    }

    static func width(_ width: CWChannelWidth) -> ChannelWidth {
        switch width {
        case .width40MHz: .mhz40
        case .width80MHz: .mhz80
        case .width160MHz: .mhz160
        default: .mhz20
        }
    }

    static func security(_ security: CWSecurity) -> SecurityKind? {
        switch security {
        case .none: .open
        case .WEP, .dynamicWEP: .wep
        case .wpaPersonal: .wpa
        case .wpaPersonalMixed: .wpaWpa2
        case .wpa2Personal, .personal: .wpa2Personal
        case .wpa3Transition: .wpa2WPA3Personal
        case .wpa3Personal: .wpa3Personal
        case .OWE, .oweTransition: .owe
        case .wpaEnterprise, .wpaEnterpriseMixed, .wpa2Enterprise, .enterprise: .wpa2Enterprise
        case .wpa3Enterprise: .wpa3Enterprise
        default: nil
        }
    }

    static func generation(_ mode: CWPHYMode) -> WiFiGeneration? {
        switch mode {
        case .mode11a, .mode11b, .mode11g: .legacy
        case .mode11n: .wifi4
        case .mode11ac: .wifi5
        case .mode11ax: .wifi6
        case .mode11be: .wifi7
        default: nil
        }
    }
}

/// Replays a recorded fixture: each scan returns the next frame, cycling. Debug builds only use it.
final class FixtureSource: ScanSource, @unchecked Sendable {
    let label: String
    let file: FixtureFile
    private let lock = NSLock()
    private var index = 0
    private let delay: Duration

    init(file: FixtureFile, delay: Duration = .milliseconds(250)) {
        self.file = file
        self.label = "Recording: \(file.name)"
        self.delay = delay
    }

    func scan() async throws -> ScanFrame {
        try await Task.sleep(for: delay)
        return lock.withLock {
            defer { index = (index + 1) % file.frames.count }
            return file.frames[index]
        }
    }

    func connection() async -> ConnectionInfo? {
        lock.withLock { file.frames[(index + file.frames.count - 1) % file.frames.count].connection }
    }
}

/// Watches the connection between scans (signal, rate, joins and leaves) through CoreWLAN events, so the
/// connection panel and menu bar stay current without polling or scanning.
final class LinkMonitor: NSObject, CWEventDelegate, @unchecked Sendable {
    private let client = CWWiFiClient.shared()
    private let onChange: @Sendable () -> Void

    init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
        super.init()
    }

    func start() {
        client.delegate = self
        for event in [CWEventType.linkQualityDidChange, .linkDidChange, .ssidDidChange, .bssidDidChange, .powerDidChange] {
            try? client.startMonitoringEvent(with: event)
        }
    }

    func stop() {
        try? client.stopMonitoringAllEvents()
        client.delegate = nil
    }

    func linkQualityDidChangeForWiFiInterface(withName interfaceName: String, rssi: Int, transmitRate: Double) { onChange() }
    func linkDidChangeForWiFiInterface(withName interfaceName: String) { onChange() }
    func ssidDidChangeForWiFiInterface(withName interfaceName: String) { onChange() }
    func bssidDidChangeForWiFiInterface(withName interfaceName: String) { onChange() }
    func powerStateDidChangeForWiFiInterface(withName interfaceName: String) { onChange() }
}
