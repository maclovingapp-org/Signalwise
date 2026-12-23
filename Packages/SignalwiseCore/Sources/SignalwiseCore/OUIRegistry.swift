import Foundation

/// Maker names for access point addresses, from the IEEE MA-L registry (the first three bytes of an address).
/// The table is bundled and compact: one "XXXXXX<tab>Name" line per assignment, compressed with LZFSE. It is
/// regenerated with `signalwise-fixtures oui <oui.csv>` from https://standards-oui.ieee.org/oui/oui.csv.
public final class OUIRegistry: Sendable {
    private let prefixes: [UInt32]
    private let names: [String]

    public var count: Int { prefixes.count }

    /// The bundled registry. Loading takes a few milliseconds; do it off the main actor.
    public static let shared: OUIRegistry = {
        guard let url = Bundle.module.url(forResource: "oui", withExtension: "lzfse"),
              let compressed = try? Data(contentsOf: url),
              let table = try? (compressed as NSData).decompressed(using: .lzfse) as Data
        else { return OUIRegistry(lines: "") }
        return OUIRegistry(lines: String(decoding: table, as: UTF8.self))
    }()

    public init(lines: String) {
        var pairs: [(UInt32, String)] = []
        pairs.reserveCapacity(40_000)
        for line in lines.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let tab = line.firstIndex(of: "\t"), let prefix = UInt32(line[..<tab], radix: 16) else { continue }
            pairs.append((prefix, String(line[line.index(after: tab)...])))
        }
        pairs.sort { $0.0 < $1.0 }
        prefixes = pairs.map(\.0)
        names = pairs.map(\.1)
    }

    /// The maker for an address like "a4:2b:b0:12:34:56", or nil for unknown and randomised addresses.
    public func maker(for address: String) -> String? {
        guard let bytes = Self.bytes(of: address), bytes.count >= 3, !Self.isLocallyAdministered(bytes) else { return nil }
        let key = UInt32(bytes[0]) << 16 | UInt32(bytes[1]) << 8 | UInt32(bytes[2])
        var low = 0
        var high = prefixes.count - 1
        while low <= high {
            let mid = (low + high) / 2
            if prefixes[mid] == key { return names[mid] }
            if prefixes[mid] < key { low = mid + 1 } else { high = mid - 1 }
        }
        return nil
    }

    /// Whether an address is randomised (locally administered): such addresses have no maker.
    public static func isRandomized(_ address: String) -> Bool {
        guard let bytes = bytes(of: address) else { return false }
        return isLocallyAdministered(bytes)
    }

    static func isLocallyAdministered(_ bytes: [UInt8]) -> Bool {
        guard let first = bytes.first else { return false }
        return first & 0x02 != 0
    }

    static func bytes(of address: String) -> [UInt8]? {
        let hex = address.filter(\.isHexDigit)
        guard hex.count == 12 else { return nil }
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return bytes
    }

    /// Shortens registry names for a table column: drops legal suffixes and trailing punctuation.
    public static func shortName(_ name: String) -> String {
        var result = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffixes = [
            "co., ltd.", "co.,ltd.", "co.,ltd", "co., ltd", "co. ltd.", "co ltd", "co.", "ltd.", "ltd", "limited", "inc.",
            "inc", "incorporated", "corporation", "corp.", "corp", "llc", "l.l.c.", "gmbh", "gmbh & co. kg", "s.a.", "sa",
            "ag", "b.v.", "bv", "s.p.a.", "spa", "pte.", "pte", "pty", "a/s", "ab", "oy", "kg", "sas", "s.a.s.", "plc",
            "company", "technology", "technologies",
        ]
        var changed = true
        while changed {
            changed = false
            let trimmed = result.trimmingCharacters(in: CharacterSet(charactersIn: " ,.-"))
            if trimmed != result { result = trimmed; changed = true }
            let lower = result.lowercased()
            for suffix in suffixes where lower.hasSuffix(" " + suffix) || lower.hasSuffix("," + suffix) {
                result = String(result.dropLast(suffix.count + 1))
                changed = true
                break
            }
        }
        return result.isEmpty ? name : result
    }
}
