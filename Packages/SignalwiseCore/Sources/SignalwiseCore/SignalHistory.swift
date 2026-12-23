import Foundation

/// Signal strength over time, per network and for the connection. Samples older than `window` are dropped,
/// and each series is capped so memory stays flat however long the app runs.
public struct SignalHistory: Sendable {
    public struct Sample: Sendable, Hashable {
        public var time: Date
        public var rssi: Int
        public var noise: Int?

        public init(time: Date, rssi: Int, noise: Int? = nil) {
            self.time = time
            self.rssi = rssi
            self.noise = noise
        }
    }

    public var window: TimeInterval
    public let capacity: Int
    public private(set) var series: [String: [Sample]] = [:]
    /// The connection's own samples (from link-quality updates, more frequent than scans).
    public private(set) var connection: [Sample] = []

    public init(window: TimeInterval = 600, capacity: Int = 400) {
        self.window = window
        self.capacity = capacity
    }

    public mutating func record(_ records: [NetworkRecord], seen: Set<String>, at date: Date) {
        for record in records where seen.contains(record.id) {
            var list = series[record.id] ?? []
            Self.append(Sample(time: date, rssi: record.rssi, noise: record.noise), to: &list, capacity: capacity)
            series[record.id] = list
        }
        prune(now: date)
    }

    public mutating func recordConnection(_ info: ConnectionInfo, at date: Date) {
        guard info.isAssociated else { return }
        if let last = connection.last, date.timeIntervalSince(last.time) < 0.5 { return }
        Self.append(Sample(time: date, rssi: info.rssi, noise: info.noise), to: &connection, capacity: capacity)
    }

    public func samples(for id: String) -> [Sample] { series[id] ?? [] }

    public mutating func removeAll() {
        series = [:]
        connection = []
    }

    /// Average signal and noise of the connection over the last `seconds`.
    public func connectionAverage(over seconds: TimeInterval, now: Date) -> (rssi: Double, noise: Double?, count: Int)? {
        let recent = connection.filter { now.timeIntervalSince($0.time) <= seconds }
        guard !recent.isEmpty else { return nil }
        let rssi = Double(recent.map(\.rssi).reduce(0, +)) / Double(recent.count)
        let noises = recent.compactMap(\.noise).filter { $0 < 0 }
        let noise = noises.isEmpty ? nil : Double(noises.reduce(0, +)) / Double(noises.count)
        return (rssi, noise, recent.count)
    }

    private static func append(_ sample: Sample, to list: inout [Sample], capacity: Int) {
        list.append(sample)
        if list.count > capacity { list.removeFirst(list.count - capacity) }
    }

    private mutating func prune(now: Date) {
        let cutoff = now.addingTimeInterval(-window)
        for (id, samples) in series {
            if let last = samples.last, last.time < cutoff {
                series[id] = nil
            } else if let first = samples.first, first.time < cutoff {
                series[id] = samples.filter { $0.time >= cutoff }
            }
        }
        if let first = connection.first, first.time < cutoff {
            connection.removeAll { $0.time < cutoff }
        }
    }
}
