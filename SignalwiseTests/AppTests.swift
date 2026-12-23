import AppKit
import Foundation
import SignalwiseCore
import SwiftUI
import Testing
@testable import Signalwise

/// The fixtures at the repository root.
func loadFixture(_ name: String) throws -> FixtureFile {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    return try FixtureFile.load(Data(contentsOf: root.appendingPathComponent("Fixtures/\(name).json")))
}

@MainActor
func makeModel(_ fixture: String) throws -> (AppModel, FixtureFile) {
    let file = try loadFixture(fixture)
    let defaults = UserDefaults(suiteName: "signalwise-tests-\(UUID().uuidString)")!
    let model = AppModel(source: FixtureSource(file: file, delay: .zero), defaults: defaults)
    return (model, file)
}

@MainActor
func publishAll(_ model: AppModel, _ file: FixtureFile) async {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    for frame in file.frames {
        await model.publish(frame, at: start.addingTimeInterval(frame.offset))
    }
}

@Suite("Colour contrast")
struct ContrastTests {
    static func luminance(_ hex: UInt32) -> Double {
        func channel(_ value: UInt32) -> Double {
            let c = Double(value) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel((hex >> 16) & 0xFF) + 0.7152 * channel((hex >> 8) & 0xFF) + 0.0722 * channel(hex & 0xFF)
    }

    static func ratio(_ a: UInt32, _ b: UInt32) -> Double {
        let (l1, l2) = (luminance(a), luminance(b))
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    /// Network series colours reach 3:1 on a tile, the minimum for graphics.
    @Test func networkColoursReach3To1() {
        for (index, tone) in Palette.networkTones.enumerated() {
            let ratio = Self.ratio(tone.hex, 0x232326)
            #expect(ratio >= 3, "network colour \(index) is \(ratio):1 on a tile")
        }
        #expect(Set(Palette.networkTones.map(\.hex)).count == Palette.networkTones.count)
    }

    /// Every colour used for text reaches 4.5:1 on a tile's lightest part and on a card.
    @Test func textColoursReach4_5To1() {
        typealias Hex = Palette.Hex
        let tones: [(String, Tone)] = [("ink", Hex.ink), ("ink2", Hex.ink2), ("mint", Hex.mint), ("yellow", Hex.yellow), ("orange", Hex.orange), ("red", Hex.red)]
        for (name, tone) in tones {
            for surface: UInt32 in [0x232326, 0x2C2C2F] {
                let ratio = Self.ratio(tone.hex, surface)
                #expect(ratio >= 4.5, "\(name) is \(ratio):1")
            }
        }
        #expect(Self.ratio(Hex.ink3.hex, 0x232326) >= 4.5)
    }
}

@Suite("Model with fixtures")
@MainActor
struct ModelTests {
    @Test func apartmentChartTableAndGraphAgree() async throws {
        let (model, file) = try makeModel("apartment-150")
        await publishAll(model, file)
        #expect(model.allNetworks.count == 150)
        #expect(model.visibleNetworks.count == 150)
        #expect(model.count(on: .ghz2_4) + model.count(on: .ghz5) + model.count(on: .ghz6) == 150)
        // The table's default order is strongest first.
        #expect(model.visibleNetworks.map(\.rssi) == model.visibleNetworks.map(\.rssi).sorted(by: >))
        // The same network has the same colour in the table and the graph series.
        let first = try #require(model.visibleNetworks.first)
        model.select(first.id)
        #expect(model.graphedIDs == [first.id])
        #expect(model.network(first.id)?.colorIndex == first.colorIndex)
        #expect(model.history.samples(for: first.id).count >= 10)
        #expect(model.chartBand == first.band)
        #expect(model.verdict.grade <= .fair)
        #expect(model.lastPublishDuration.map { $0 < .milliseconds(200) } == true)
    }

    @Test func filtersSearchAndSort() async throws {
        let (model, file) = try makeModel("apartment-150")
        await publishAll(model, file)
        model.tableBand = .band(.ghz6)
        #expect(model.visibleNetworks.count == 21)
        #expect(model.visibleNetworks.allSatisfy { $0.band == .ghz6 })
        model.tableBand = .all
        model.search = "corner flat"
        #expect(model.visibleNetworks.count >= 3)
        #expect(model.visibleNetworks.allSatisfy { $0.displayName.lowercased().contains("corner flat") })
        #expect(model.visibleNetworks.filter { $0.displayName == "Corner Flat" }.count == 3)
        model.search = ""
        model.sort(by: .channel)
        #expect(model.sortAscending)
        let channels = model.visibleNetworks.map { [Band.allCases.firstIndex(of: $0.band)!, $0.placement.primary] }
        #expect(channels == channels.sorted { ($0[0], $0[1]) < ($1[0], $1[1]) })
        model.sort(by: .channel)
        #expect(!model.sortAscending)
        model.hideFaint = true
        #expect(model.visibleNetworks.allSatisfy { $0.rssi >= -88 || $0.isCurrent })
    }

    @Test func keyboardSelectionAndUndoablePins() async throws {
        let (model, file) = try makeModel("quiet-house")
        await publishAll(model, file)
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        model.moveSelection(by: 1)
        #expect(model.selection == [model.visibleNetworks[0].id])
        model.moveSelection(by: 1, extending: true)
        #expect(model.selection.count == 2)
        undo.beginUndoGrouping()
        model.togglePinSelection()
        undo.endUndoGrouping()
        #expect(model.pinned.count == 2)
        undo.undo()
        #expect(model.pinned.isEmpty)
        undo.redo()
        #expect(model.pinned.count == 2)
        model.selectAll()
        #expect(model.selection.count == model.visibleNetworks.count)
    }

    @Test func adviceDiffersBetweenCrowdedAndClean() async throws {
        let (crowded, crowdedFile) = try makeModel("apartment-150")
        await publishAll(crowded, crowdedFile)
        let (clean, cleanFile) = try makeModel("quiet-house")
        await publishAll(clean, cleanFile)
        #expect(crowded.advice.contains { $0.severity == .warning })
        #expect(!clean.advice.contains { $0.severity == .warning })
        #expect(crowded.advice.count > clean.advice.count)
        #expect(clean.verdict.grade == .excellent)
    }

    @Test func namesHiddenIsReduced() async throws {
        let (model, file) = try makeModel("names-hidden")
        await publishAll(model, file)
        #expect(!model.namesRevealed)
        #expect(model.allNetworks.allSatisfy { $0.displayName == "Name hidden" && $0.beacon == nil })
        #expect(model.allNetworks.count > 140)
    }

    @Test func scansOnlyWhileVisibleAndNotPaused() async throws {
        let (model, _) = try makeModel("quiet-house")
        model.windowVisible = false
        model.updateLoop()
        #expect(!model.isLoopRunning)
        #expect(model.state == .hidden)
        model.windowVisible = true
        #expect(model.isLoopRunning)
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.scanCount >= 1)
        model.isPaused = true
        #expect(!model.isLoopRunning)
        #expect(model.state == .paused)
        let count = model.scanCount
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.scanCount == count)
        model.isPaused = false
        #expect(model.isLoopRunning)
        model.windowVisible = false
    }
}

@Suite("Table layout")
struct TableLayoutTests {
    @Test func narrowTablesDropLowPriorityColumns() {
        let wide = TableLayout.columns(for: 1400, scale: 1).map(\.id)
        let narrow = TableLayout.columns(for: 720, scale: 1).map(\.id)
        #expect(wide.count == 13)
        #expect(narrow.contains("name") && narrow.contains("signal") && narrow.contains("channel"))
        #expect(!narrow.contains("address"))
        #expect(narrow.count < wide.count)
    }

    @Test func formatting() {
        #expect(Format.dBm(-67) == "\u{2212}67")
        #expect(Format.rate(1201) == "1.2 Gb/s")
        #expect(Format.rate(144) == "144 Mb/s")
        let now = Date()
        #expect(Format.age(now, latest: now) == "Now")
        #expect(Format.age(now.addingTimeInterval(-90), latest: now) == "1 min")
    }
}

@Suite("Chart performance")
@MainActor
struct ChartPerformanceTests {
    /// The channel chart draws 150 networks well inside a 60 fps frame (16.7 ms), measured offscreen.
    @Test func chartDrawsAFrameInTime() async throws {
        let (model, file) = try makeModel("apartment-150")
        await publishAll(model, file)
        let all = model.allNetworks
        // Worst case: every network on one chart.
        let chart = ChannelChart(band: .ghz2_4, networks: all.map { network in
            var copy = network
            copy.placement = ChannelPlacement(band: .ghz2_4, primary: max(1, min(13, network.placement.primary % 13 + 1)), width: .mhz20)
            return copy
        }, selection: [all[3].id], hoveredID: all[5].id)
            .frame(width: 1100, height: 320)
        let renderer = ImageRenderer(content: chart)
        renderer.scale = 2
        _ = renderer.cgImage
        let clock = ContinuousClock()
        let frames = 30
        let elapsed = clock.measure {
            for _ in 0..<frames { _ = renderer.cgImage }
        }
        let perFrame = elapsed / frames
        #expect(perFrame < .milliseconds(16), "one chart frame took \(perFrame)")
    }
}
