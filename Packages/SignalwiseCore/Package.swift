// swift-tools-version: 6.2
import PackageDescription

// Signalwise's domain logic: channel maths, the 802.11 information element parser, maker lookup,
// network tracking, signal history, advice, CSV export and recorded fixtures. No interface code and
// no CoreWLAN: the app's scan service turns CoreWLAN results into `Sighting`s.
let package = Package(
    name: "SignalwiseCore",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SignalwiseCore", targets: ["SignalwiseCore"]),
    ],
    targets: [
        .target(
            name: "SignalwiseCore",
            resources: [.copy("Resources/oui.lzfse")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        // Regenerates the recorded fixtures in ../../Fixtures (deterministic) and the maker table.
        .executableTarget(
            name: "signalwise-fixtures",
            dependencies: ["SignalwiseCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "SignalwiseCoreTests",
            dependencies: ["SignalwiseCore"],
            resources: [.copy("Resources")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
