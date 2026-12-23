import Foundation
import SignalwiseCore

// Maintenance tool for Signalwise's data files. Not shipped in the app.
//
//   signalwise-fixtures fixtures <dir>              writes the synthesised fixtures (deterministic)
//   signalwise-fixtures oui <oui.csv> <out.lzfse>   builds the maker table from the IEEE MA-L registry CSV
//   signalwise-fixtures capture <scan.json> <out>   wraps a raw capture (see script/capture-scan.swift) as a fixture

let arguments = Array(CommandLine.arguments.dropFirst())

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

switch arguments.first {
case "fixtures":
    guard arguments.count == 2 else { fail("usage: signalwise-fixtures fixtures <dir>") }
    let directory = URL(fileURLWithPath: arguments[1], isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let files: [(String, FixtureFile)] = [
        ("apartment-150.json", FixtureFactory.apartment()),
        ("quiet-house.json", FixtureFactory.quietHouse()),
        ("names-hidden.json", FixtureFactory.namesHidden()),
    ]
    for (name, file) in files {
        try file.encoded().write(to: directory.appendingPathComponent(name), options: .atomic)
        let count = Set(file.frames.flatMap { $0.observations.map { $0.bssid ?? "\($0.band)\($0.channel)\($0.rssi)" } }).count
        print("\(name): \(file.frames.count) frames, \(count) networks")
    }

case "oui":
    guard arguments.count == 3 else { fail("usage: signalwise-fixtures oui <oui.csv> <out.lzfse>") }
    let csv = try String(contentsOf: URL(fileURLWithPath: arguments[1]), encoding: .utf8)
    var entries: [String: String] = [:]
    for line in csv.split(whereSeparator: \.isNewline).dropFirst() {
        // Registry,Assignment,"Organization Name",Address — only the first three fields matter.
        var fields: [String] = []
        var field = ""
        var quoted = false
        for character in line {
            if character == "\"" { quoted.toggle(); continue }
            if character == "," && !quoted {
                fields.append(field)
                field = ""
                if fields.count == 3 { break }
                continue
            }
            field.append(character)
        }
        if fields.count < 3 { fields.append(field) }
        guard fields.count >= 3, fields[0] == "MA-L", fields[1].count == 6 else { continue }
        entries[fields[1].uppercased()] = OUIRegistry.shortName(fields[2])
    }
    let table = entries.keys.sorted().map { "\($0)\t\(entries[$0]!)" }.joined(separator: "\n") + "\n"
    let compressed = try (Data(table.utf8) as NSData).compressed(using: .lzfse) as Data
    try compressed.write(to: URL(fileURLWithPath: arguments[2]), options: .atomic)
    print("\(entries.count) prefixes, \(table.utf8.count) bytes, \(compressed.count) compressed")

case "capture":
    guard arguments.count == 3 else { fail("usage: signalwise-fixtures capture <scan.json> <out.json>") }
    let data = try Data(contentsOf: URL(fileURLWithPath: arguments[1]))
    let frame = try FixtureFile.decoder().decode(ScanFrame.self, from: data)
    let file = FixtureFile(
        name: "Recorded scan", summary: "A real scan recorded on a Mac with \(frame.observations.count) networks.",
        source: "Recorded on a Mac with CoreWLAN.", recordedAt: Date(), frames: [frame]
    )
    try file.encoded().write(to: URL(fileURLWithPath: arguments[2]), options: .atomic)
    print("wrote \(frame.observations.count) networks")

default:
    fail("usage: signalwise-fixtures fixtures <dir> | oui <oui.csv> <out.lzfse> | capture <scan.json> <out.json>")
}
