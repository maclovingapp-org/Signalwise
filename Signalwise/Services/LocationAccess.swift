import AppKit
import CoreLocation
import Observation

/// Location permission, which macOS requires before it reveals Wi-Fi names, addresses and beacons.
/// Signalwise only reads and requests the authorization: it never starts location updates and never asks for
/// a position.
@Observable
@MainActor
final class LocationAccess: NSObject, CLLocationManagerDelegate {
    enum Status: Equatable {
        case notDetermined, denied, restricted, allowed

        var name: String {
            switch self {
            case .notDetermined: "Not allowed yet"
            case .denied: "Not allowed"
            case .restricted: "Blocked by this Mac's settings"
            case .allowed: "Allowed"
            }
        }
    }

    private(set) var status: Status = .notDetermined
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        status = Self.map(manager.authorizationStatus)
    }

    var isAllowed: Bool { status == .allowed }

    /// Asks macOS for permission (the system prompt) the first time, and opens System Settings after that.
    func requestOrOpenSettings() {
        switch status {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            openSettings()
        case .allowed:
            break
        }
    }

    func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = Self.map(manager.authorizationStatus)
        Task { @MainActor in self.status = status }
    }

    nonisolated static func map(_ status: CLAuthorizationStatus) -> Status {
        switch status {
        case .authorizedAlways: .allowed
        case .denied: .denied
        case .restricted: .restricted
        default: status.rawValue == 4 ? .allowed : .notDetermined // 4: authorizedWhenInUse
        }
    }
}
