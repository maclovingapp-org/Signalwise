import Foundation

/// Writes the network table as CSV (RFC 4180, UTF-8, CRLF line ends) for spreadsheets.
public enum CSVExport {
    public static let columns = [
        "Name", "Hidden", "Address", "Maker", "Band", "Channel", "Centre channel", "Width (MHz)", "Signal (dBm)",
        "Noise (dBm)", "SNR (dB)", "Security", "Wi-Fi generation", "Streams", "Max rate (Mb/s)", "Connected",
        "First seen", "Last seen",
    ]

    public static func csv(for networks: [NetworkRecord]) -> String {
        let dates = ISO8601DateFormatter()
        dates.formatOptions = [.withInternetDateTime]
        var lines = [columns.map(field).joined(separator: ",")]
        for network in networks {
            let row: [String] = [
                network.name ?? "",
                network.isHidden ? "yes" : "no",
                network.address ?? "",
                network.isRandomizedAddress ? "Randomised address" : (network.maker ?? ""),
                network.band.rawValue,
                "\(network.placement.primary)",
                "\(network.placement.center)",
                "\(network.placement.width.rawValue)",
                "\(network.rssi)",
                network.noise.map(String.init) ?? "",
                network.snr.map(String.init) ?? "",
                network.security.name,
                network.generation?.name ?? "",
                network.beacon?.spatialStreams.map(String.init) ?? "",
                network.maxRate.map { String(format: "%.0f", $0) } ?? "",
                network.isCurrent ? "yes" : "no",
                dates.string(from: network.firstSeen),
                dates.string(from: network.lastSeen),
            ]
            lines.append(row.map(field).joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// Quotes a field when needed. Text that a spreadsheet would run as a formula (a network name starting with
    /// "=", "+", "-" or "@") gets a leading apostrophe so it stays text.
    static func field(_ value: String) -> String {
        var value = value
        // Scalars, not characters: "\r\n" is one Character that equals neither "\r" nor "\n", and network names
        // come from whoever runs the access point.
        if let first = value.unicodeScalars.first, "=+-@\t\r\n".unicodeScalars.contains(first), Double(value) == nil {
            value = "'" + value
        }
        if value.unicodeScalars.contains(where: { ",\"\n\r".unicodeScalars.contains($0) }) {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
