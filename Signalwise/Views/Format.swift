import Foundation
import SignalwiseCore

/// Text for numbers and states. Minus signs are real minus signs (U+2212) so negative readings line up.
enum Format {
    static func dBm(_ value: Int?) -> String {
        guard let value else { return "–" }
        return value < 0 ? "\u{2212}\(-value)" : "\(value)"
    }

    static func dBmUnit(_ value: Int?) -> String {
        guard let value else { return "–" }
        return "\(dBm(value)) dBm"
    }

    /// How a signal moved between the first and last recorded reading, such as "↑ 4 dB" "in 5 min". Needs half a
    /// minute of readings.
    static func change(_ samples: [SignalHistory.Sample]) -> (value: Int, text: String, span: String)? {
        guard let first = samples.first, let last = samples.last else { return nil }
        let seconds = last.time.timeIntervalSince(first.time)
        guard seconds >= 30 else { return nil }
        let value = last.rssi - first.rssi
        let span = seconds < 90 ? "in \(Int(seconds.rounded())) s" : "in \(Int((seconds / 60).rounded())) min"
        return (value, value == 0 ? "No change" : "\(value > 0 ? "↑" : "↓") \(abs(value)) dB", span)
    }

    /// A signal on a 0 to 1 scale: -95 dBm empty, -40 dBm full.
    static func signalFraction(_ rssi: Int) -> Double { min(max(Double(rssi + 95) / 55, 0), 1) }

    static func dB(_ value: Int?) -> String {
        guard let value else { return "–" }
        return "\(value)"
    }

    static func rate(_ value: Double?) -> String {
        guard let value, value > 0 else { return "–" }
        return value >= 1000 ? String(format: "%.1f Gb/s", value / 1000) : "\(Int(value.rounded())) Mb/s"
    }

    static func mhz(_ value: Double) -> String { "\(Int(value.rounded())) MHz" }

    /// Age relative to the latest scan: "Now", "40 s", "3 min".
    static func age(_ date: Date, latest: Date?) -> String {
        let seconds = Int((latest ?? date).timeIntervalSince(date).rounded())
        if seconds < 5 { return "Now" }
        if seconds < 60 { return "\(seconds) s" }
        return "\(seconds / 60) min"
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .standard)
    }

    static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded())) %" }

    static func width(_ placement: ChannelPlacement, beacon: BeaconInfo?) -> String {
        beacon?.isEightyPlusEighty == true ? "80+80" : "\(placement.width.rawValue)"
    }
}
