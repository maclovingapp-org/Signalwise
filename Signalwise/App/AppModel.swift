import AppKit
import Observation
import os
import SignalwiseCore
import UniformTypeIdentifiers

/// Signalwise's state: the scan loop, the tracked networks, advice, filters, selection and settings.
/// Scans run only while the window is visible (or when the person turns on background scanning), at the
/// interval they choose. Each scan is decoded off the main actor and published in one step.
@Observable
@MainActor
final class AppModel {
    enum ScanState: Equatable {
        case starting, scanning, idle, paused, hidden, failed(String), noHardware
    }

    enum TableBand: Hashable { case all, band(Band) }

    enum SortKey: String, CaseIterable, Identifiable {
        case name, address, maker, band, channel, width, signal, noise, snr, security, generation, lastSeen
        var id: String { rawValue }
        var title: String {
            switch self {
            case .name: "Name"
            case .address: "Address"
            case .maker: "Maker"
            case .band: "Band"
            case .channel: "Channel"
            case .width: "Width"
            case .signal: "Signal"
            case .noise: "Noise"
            case .snr: "SNR"
            case .security: "Security"
            case .generation: "Wi-Fi"
            case .lastSeen: "Seen"
            }
        }
        /// Signal-like columns read best strongest first.
        var defaultAscending: Bool { ![.signal, .snr, .width, .generation, .security, .lastSeen].contains(self) }
    }

    enum SideTab: String { case advice, channels, details }

    static let log = Logger(subsystem: "com.macloving.signalwise", category: "scan")
    static let intervals = [10, 20, 30, 60]

    let location = LocationAccess()
    private(set) var source: any ScanSource
    private(set) var tracker = NetworkTracker()
    private(set) var history = SignalHistory()
    private(set) var allNetworks: [NetworkRecord] = []
    private(set) var visibleNetworks: [NetworkRecord] = []
    private(set) var advice: [Advice] = []
    /// Channel loads and the best channels, per band.
    private(set) var plans: [Band: BandPlan] = [:]
    private(set) var connection: ConnectionInfo?
    private(set) var verdict = ConnectionVerdict(connection: nil)
    private(set) var state: ScanState = .starting
    private(set) var lastScan: Date?
    private(set) var lastScanDuration: Duration?
    /// Time from a scan arriving to it being on screen (decode, track, advise, publish).
    private(set) var lastPublishDuration: Duration?
    private(set) var namesRevealed = true
    private(set) var scanCount = 0
    private(set) var isUsingFixture = false
    /// The last scan as it arrived (Debug: saved as a fixture on request).
    private(set) var lastFrame: ScanFrame?

    var isPaused = false { didSet { updateLoop() } }
    var windowVisible = false { didSet { updateLoop() } }
    var tableBand: TableBand = .all { didSet { refreshVisible() } }
    var chartBand: Band = .ghz2_4
    var search = "" { didSet { refreshVisible() } }
    var sortKey: SortKey = .signal { didSet { refreshVisible() } }
    var sortAscending = false { didSet { refreshVisible() } }
    var selection: Set<String> = [] { didSet { selectionDidChange(from: oldValue) } }
    /// The row the keyboard moves from (the last one clicked or arrowed to).
    var anchorID: String?
    private(set) var pinned: [String] = []
    var sideTab: SideTab = .advice
    var showsSidePanel = true
    var hoveredID: String?
    weak var undoManager: UndoManager?

    // Settings.
    var scanInterval: Int { didSet { defaults.set(scanInterval, forKey: "scanInterval"); restartLoop() } }
    var scanInBackground: Bool { didSet { defaults.set(scanInBackground, forKey: "scanInBackground"); updateLoop() } }
    var hideFaint: Bool { didSet { defaults.set(hideFaint, forKey: "hideFaint"); refreshVisible() } }
    var showMenuBar: Bool { didSet { defaults.set(showMenuBar, forKey: "showMenuBar"); updateLinkMonitor() } }
    var textSize: TextSize { didSet { defaults.set(textSize.rawValue, forKey: "textSize") } }

    private let defaults: UserDefaults
    private var loopTask: Task<Void, Never>?
    private var linkMonitor: LinkMonitor?
    private var connectionTask: Task<Void, Never>?

    init(source: (any ScanSource)? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let interval = defaults.integer(forKey: "scanInterval")
        scanInterval = Self.intervals.contains(interval) ? interval : 20
        scanInBackground = defaults.bool(forKey: "scanInBackground")
        hideFaint = defaults.bool(forKey: "hideFaint")
        showMenuBar = defaults.bool(forKey: "showMenuBar")
        textSize = TextSize(rawValue: defaults.string(forKey: "textSize") ?? "") ?? .standard
        let flag = LocationFlag(false)
        self.locationFlag = flag
        self.source = source ?? CoreWLANSource(namesRevealed: { flag.value })
        isUsingFixture = source is FixtureSource
        flag.value = location.isAllowed
        observeLocation()
        // The maker table loads off the main actor before the first scan needs it.
        Task.detached(priority: .utility) { _ = OUIRegistry.shared.count }
    }

    /// Location status, readable from the CoreWLAN queue.
    private let locationFlag: LocationFlag

    private func observeLocation() {
        withObservationTracking { _ = location.status } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                let wasAllowed = self.locationFlag.value
                self.locationFlag.value = self.location.isAllowed
                if self.location.isAllowed && !wasAllowed {
                    // Names just became available: forget the anonymous networks and scan again.
                    self.tracker.reset()
                    self.history.removeAll()
                    self.scanNow()
                }
                self.observeLocation()
            }
        }
    }

    // MARK: Scanning

    var isScanning: Bool { state == .scanning || (state == .starting && loopTask != nil) }
    var isLoopRunning: Bool { loopTask != nil }

    private var shouldScan: Bool {
        !isPaused && (windowVisible || scanInBackground) && state != .noHardware
    }

    func updateLoop() {
        #if DEBUG
        if isFrozenForSnapshots { return }
        #endif
        if shouldScan {
            guard loopTask == nil else { return }
            loopTask = Task { [weak self] in await self?.runLoop() }
        } else {
            stopLoop()
            if state != .noHardware { state = isPaused ? .paused : .hidden }
        }
        updateLinkMonitor()
    }

    private func stopLoop() {
        loopTask?.cancel()
        loopTask = nil
    }

    private func restartLoop() {
        guard loopTask != nil else { return }
        stopLoop()
        updateLoop()
    }

    private func runLoop() async {
        while !Task.isCancelled {
            await scanOnce()
            if state == .noHardware { loopTask = nil; return }
            try? await Task.sleep(for: .seconds(scanInterval))
        }
    }

    /// Scans now. While the loop runs, restarts it so the next scan is a full interval away.
    func scanNow() {
        guard !isScanning else { return }
        if loopTask != nil {
            stopLoop()
            updateLoop()
        } else {
            Task { await scanOnce() }
        }
    }

    private func scanOnce() async {
        if state != .starting { state = .scanning }
        let clock = ContinuousClock()
        let started = clock.now
        do {
            let frame = try await source.scan()
            guard !Task.isCancelled || loopTask == nil else { return }
            lastScanDuration = clock.now - started
            await publish(frame)
            state = isPaused ? .paused : (shouldScan ? .idle : .hidden)
        } catch ScanError.noInterface {
            state = .noHardware
        } catch is CancellationError {
            return
        } catch {
            Self.log.error("scan failed: \(error.localizedDescription, privacy: .public)")
            state = .failed(error.localizedDescription)
        }
    }

    /// Decodes and tracks a scan off the main actor, then publishes it in one step.
    func publish(_ frame: ScanFrame, at date: Date = Date()) async {
        let clock = ContinuousClock()
        let started = clock.now
        let tracker = self.tracker
        let history = self.history
        let result = await Task.detached(priority: .userInitiated) {
            Self.process(frame, tracker: tracker, history: history, at: date)
        }.value
        self.tracker = result.tracker
        self.history = result.history
        allNetworks = result.networks
        advice = result.advice
        plans = result.plans
        connection = frame.connection
        lastFrame = frame
        namesRevealed = frame.namesRevealed
        lastScan = date
        scanCount += 1
        updateVerdict()
        refreshVisible()
        if !selection.isEmpty { selection = selection.filter { result.tracker.records[$0] != nil } }
        pinned.removeAll { result.tracker.records[$0] == nil }
        lastPublishDuration = clock.now - started
        Self.log.debug("published \(result.networks.count) networks in \(String(describing: clock.now - started), privacy: .public)")
    }

    nonisolated static func process(_ frame: ScanFrame, tracker: NetworkTracker, history: SignalHistory, at date: Date)
        -> (tracker: NetworkTracker, history: SignalHistory, networks: [NetworkRecord], advice: [Advice], plans: [Band: BandPlan]) {
        var tracker = tracker
        var history = history
        let seen = tracker.ingest(frame, at: date, registry: .shared)
        let networks = tracker.networks
        history.record(networks, seen: seen, at: date)
        if let connection = frame.connection { history.recordConnection(connection, at: date) }
        let advice = Advisor.advice(networks: networks, connection: frame.connection, history: history, now: date)
        let plans = Dictionary(uniqueKeysWithValues: Band.allCases.map { ($0, BandPlan(band: $0, networks: networks, connection: frame.connection)) })
        return (tracker, history, networks, advice, plans)
    }

    private func updateVerdict() {
        let crowded = advice.contains { $0.kind == .channel && $0.severity >= .suggestion && $0.band == connection?.band }
        let security = allNetworks.first(where: \.isCurrent)?.security ?? connection?.security
        verdict = ConnectionVerdict(connection: connection, crowdedChannel: crowded, weakSecurity: security?.isWeak ?? false)
    }

    // MARK: Connection between scans

    private func updateLinkMonitor() {
        let wanted = !isUsingFixture && (windowVisible || showMenuBar)
        if wanted, linkMonitor == nil {
            let monitor = LinkMonitor { [weak self] in
                Task { @MainActor in self?.refreshConnection() }
            }
            monitor.start()
            linkMonitor = monitor
        } else if !wanted, let monitor = linkMonitor {
            monitor.stop()
            linkMonitor = nil
        }
    }

    /// Re-reads the connection (cheap, no scan) after a link event. Coalesces bursts of events.
    func refreshConnection() {
        guard connectionTask == nil else { return }
        connectionTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            let info = await source.connection()
            connection = info
            if let info { history.recordConnection(info, at: Date()) }
            updateVerdict()
            connectionTask = nil
        }
    }

    // MARK: Table

    var currentNetwork: NetworkRecord? { allNetworks.first(where: \.isCurrent) }

    func network(_ id: String) -> NetworkRecord? { tracker.records[id] }

    var selectedNetworks: [NetworkRecord] {
        visibleNetworks.filter { selection.contains($0.id) } + allNetworks.filter { selection.contains($0.id) && !visibleNetworks.contains($0) }
    }

    var detailNetwork: NetworkRecord? {
        if let anchorID, selection.contains(anchorID), let network = network(anchorID) { return network }
        return selectedNetworks.first
    }

    func count(on band: Band) -> Int { allNetworks.filter { $0.band == band }.count }

    func refreshVisible() {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        var list = allNetworks.filter { network in
            if case let .band(band) = tableBand, network.band != band { return false }
            if hideFaint && network.rssi < -88 && !network.isCurrent { return false }
            guard !query.isEmpty else { return true }
            return network.displayName.lowercased().contains(query)
                || (network.address?.contains(query) ?? false)
                || (network.maker?.lowercased().contains(query) ?? false)
                || network.security.name.lowercased().contains(query)
                || "\(network.placement.primary)" == query
        }
        let ascending = sortAscending
        let key = sortKey
        list.sort { a, b in
            let order = Self.compare(a, b, key)
            if order == .orderedSame { return a.rssi != b.rssi ? a.rssi > b.rssi : a.id < b.id }
            return ascending ? order == .orderedAscending : order == .orderedDescending
        }
        visibleNetworks = list
    }

    nonisolated static func compare(_ a: NetworkRecord, _ b: NetworkRecord, _ key: SortKey) -> ComparisonResult {
        func cmp<T: Comparable>(_ x: T, _ y: T) -> ComparisonResult { x < y ? .orderedAscending : x > y ? .orderedDescending : .orderedSame }
        switch key {
        case .name: return a.displayName.localizedStandardCompare(b.displayName)
        case .address: return cmp(a.address ?? "~", b.address ?? "~")
        case .maker: return cmp(a.maker ?? "~", b.maker ?? "~")
        case .band: return cmp(a.band, b.band) == .orderedSame ? cmp(a.placement.primary, b.placement.primary) : cmp(a.band, b.band)
        case .channel: return cmp(a.band, b.band) == .orderedSame ? cmp(a.placement.primary, b.placement.primary) : cmp(a.band, b.band)
        case .width: return cmp(a.placement.width, b.placement.width)
        case .signal: return cmp(a.rssi, b.rssi)
        case .noise: return cmp(a.noise ?? -200, b.noise ?? -200)
        case .snr: return cmp(a.snr ?? -200, b.snr ?? -200)
        case .security: return cmp(a.security, b.security)
        case .generation: return cmp(a.generation ?? .legacy, b.generation ?? .legacy)
        case .lastSeen: return cmp(a.lastSeen, b.lastSeen)
        }
    }

    func sort(by key: SortKey) {
        if sortKey == key {
            sortAscending.toggle()
        } else {
            sortKey = key
            sortAscending = key.defaultAscending
        }
    }

    private func selectionDidChange(from old: Set<String>) {
        guard selection != old else { return }
        if let anchorID, !selection.contains(anchorID) { self.anchorID = selection.first }
        if anchorID == nil { anchorID = selection.first }
        if let network = detailNetwork, selection.count == 1 { chartBand = network.band }
    }

    /// Selects one row (a click), or extends the selection (⌘-click, ⇧-click).
    func select(_ id: String, extending: Bool = false, range: Bool = false) {
        if range, let anchorID, let from = visibleNetworks.firstIndex(where: { $0.id == anchorID }),
           let to = visibleNetworks.firstIndex(where: { $0.id == id }) {
            selection = Set(visibleNetworks[min(from, to)...max(from, to)].map(\.id))
            return
        }
        if extending {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        } else {
            selection = [id]
        }
        anchorID = id
    }

    /// Moves the selection up or down the table (arrow keys).
    func moveSelection(by offset: Int, extending: Bool = false) {
        guard !visibleNetworks.isEmpty else { return }
        let current = anchorID.flatMap { id in visibleNetworks.firstIndex { $0.id == id } }
        let next = current.map { min(max($0 + offset, 0), visibleNetworks.count - 1) } ?? (offset > 0 ? 0 : visibleNetworks.count - 1)
        let id = visibleNetworks[next].id
        if extending { selection.insert(id) } else { selection = [id] }
        anchorID = id
    }

    func selectAll() { selection = Set(visibleNetworks.map(\.id)) }

    // MARK: Graph

    /// The networks drawn in the signal graph: pinned ones, then the selection (at most ten lines).
    var graphedIDs: [String] {
        var ids = pinned
        for network in selectedNetworks where !ids.contains(network.id) { ids.append(network.id) }
        return Array(ids.prefix(10))
    }

    func isPinned(_ id: String) -> Bool { pinned.contains(id) }

    /// Pins or unpins the selection in the graph. Undoable.
    func togglePinSelection() {
        let ids = selectedNetworks.map(\.id)
        guard !ids.isEmpty else { return }
        let allPinned = ids.allSatisfy(isPinned)
        setPinned(allPinned ? pinned.filter { !ids.contains($0) } : pinned + ids.filter { !isPinned($0) },
                  actionName: allPinned ? "Remove from Graph" : "Keep in Graph")
    }

    func clearGraph() {
        guard !pinned.isEmpty else { return }
        setPinned([], actionName: "Clear Graph")
    }

    func setPinned(_ ids: [String], actionName: String) {
        let old = pinned
        pinned = ids
        undoManager?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.setPinned(old, actionName: actionName) }
        }
        undoManager?.setActionName(actionName)
    }

    // MARK: Export

    var exportFileName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        return "Signalwise networks \(formatter.string(from: lastScan ?? Date())).csv"
    }

    /// Exports the table as shown (filters and order) through the save panel.
    func exportCSV() {
        let rows = visibleNetworks
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = exportFileName
        panel.message = rows.count == allNetworks.count
            ? "Exports all \(rows.count) networks."
            : "Exports the \(rows.count) networks the table shows (filters apply)."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(CSVExport.csv(for: rows).utf8).write(to: url, options: .atomic)
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Signalwise couldn't save the file."
            alert.runModal()
        }
    }

    /// Tab-separated text of networks, for copy and drag.
    func text(for networks: [NetworkRecord]) -> String {
        CSVExport.csv(for: networks)
    }

    // MARK: Sources

    /// Switches to a recorded fixture (Debug builds) or back to live scanning.
    func use(source newSource: any ScanSource) {
        stopLoop()
        source = newSource
        isUsingFixture = newSource is FixtureSource
        tracker.reset()
        history.removeAll()
        allNetworks = []
        visibleNetworks = []
        advice = []
        plans = [:]
        selection = []
        pinned = []
        state = .starting
        updateLinkMonitor()
        updateLoop()
        if loopTask == nil { Task { await scanOnce() } }
    }

    #if DEBUG
    /// Stops scanning but keeps the normal status line, for review screenshots.
    /// Screenshot runs: stop scanning and keep showing the normal idle state, whatever the hidden window reports.
    private(set) var isFrozenForSnapshots = false

    func freezeForSnapshots() {
        stopLoop()
        isFrozenForSnapshots = true
        state = .idle
    }
    #endif

    func useLiveScanning() {
        let flag = locationFlag
        use(source: CoreWLANSource(namesRevealed: { flag.value }))
    }
}

/// A Bool shared with the CoreWLAN queue.
final class LocationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Bool
    init(_ value: Bool) { stored = value }
    var value: Bool {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
