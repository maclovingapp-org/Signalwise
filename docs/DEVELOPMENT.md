# Working on Signalwise

## What it does

- **Networks table.** Name, access point address and maker, band (2.4, 5 and 6 GHz), channel and width,
  signal, noise, signal-to-noise, security, Wi-Fi generation and when it was last seen. Sort by any column,
  filter by band, hide faint networks, search by name, address or maker. Hidden networks show as hidden.
- **Channel chart.** One per band; each network is a shape across the channels it occupies, as tall as its
  signal, in the same colour it has in the table and the graph. Hover for a readout, click to select.
- **Signal over time.** For the selected networks and any kept in the graph (Space or ⌘G), plus your own
  connection as a dashed line.
- **Your connection.** Signal, noise, SNR, transmit rate, channel, band, width, security and generation, with
  a plain-language verdict.
- **Advice.** The least crowded channel per band, whether to move to 5 or 6 GHz, security to upgrade, an
  access point that is too far away, 20 MHz on a crowded 2.4 GHz band. Each item says what it is based on.
- **Details.** Decoded from the beacon: rates, spatial streams, highest rate, channel widths, beamforming,
  BSS colour, 6 GHz power type, WPA versions, authentication and ciphers, protected management frames,
  802.11k/r/v, Passpoint, country, connected devices, channel load, and the raw element list.
- **Pause, Scan Now, Export to CSV, menu bar readout** (optional).

## Architecture

```
Packages/SignalwiseCore      Domain logic, no UI, no CoreWLAN (Swift Testing)
  Channels.swift             Bands, channel ↔ frequency, widths, centre channels, overlap
  InformationElements.swift  802.11 element reader (bounds-checked, never traps)
  BeaconInfo.swift           Decodes HT/VHT/HE/EHT, RSN/WPA, country, BSS load, roaming, rates
  Security.swift             Cipher and AKM suites, security classification
  OUIRegistry.swift          IEEE maker lookup from the bundled table; randomised-address detection
  NetworkTracker.swift       Merges scans, keeps last-seen, matches anonymous networks
  SignalHistory.swift        Bounded per-network and connection series
  Advisor.swift              Advice with its basis; connection verdict
  CSVExport.swift            RFC 4180 export with formula-injection guard
  BeaconBuilder / Fixtures   Spec-exact beacon encoder and the deterministic recorded fixtures
  signalwise-fixtures        Tool: regenerates fixtures and the maker table
Signalwise/                  The app (SwiftUI, AppKit where it behaves better)
  App/AppModel.swift         Scan loop, publishing, filters, selection, graph, export
  Services/ScanSources.swift CoreWLAN adapter (serial queue), fixture replay, link-event monitor
  Services/LocationAccess    Location authorization only (never a position)
  Design/                    Tokens, glyphs, controls (docs/design-system.md)
  Views/                     Main window, chart, graph, table, side panel, inspector, settings, onboarding
Fixtures/                    Recorded scans (Debug fixture mode, tests, screenshots)
```

Each scan runs on a CoreWLAN serial queue, is decoded and tracked off the main actor, and is published in one
step; the chart is a single Canvas pass.

## Permissions and privacy

One permission, Location, because macOS reveals Wi-Fi names, addresses and beacons only to apps with Location
access. Signalwise asks only when you choose Show Names, never reads, stores or sends your position, and makes
no network connections of its own (MaclovingKit checks for updates). Without Location you still see channels,
widths and signal, with names hidden. Details: `docs/Permissions.md`.

## Data

- Settings: `~/Library/Containers/com.macloving.signalwise/Data/Library/Preferences/com.macloving.signalwise.plist`
  (scan interval, background scanning, text size, faint-network filter, menu bar readout, onboarding shown).
- Scan results live in memory only (the last five minutes). Nothing is written unless you export a CSV.
- Logs (Console, subsystem `com.macloving.signalwise`) contain counts and timings, never names or addresses.

## Build, test, run

In short: `script/build_and_run.sh`, `script/test.sh`, `script/build_and_run.sh --fixture apartment-150` for a recorded scan.

## Troubleshooting

- **Every network says "Name hidden".** Location access is off. Click Show Names (or Scan › Show Network
  Names…); if you declined before, turn on Signalwise in System Settings › Privacy & Security › Location
  Services.
- **Video calls stutter while Signalwise is open.** Each scan pauses Wi-Fi traffic for a moment. Choose a
  longer interval in Settings, or pause scanning (⇧⌘P).
- **"No Wi-Fi hardware".** The Mac has no Wi-Fi interface Signalwise can read (for example, a Mac mini with
  Wi-Fi removed, or a virtual machine).
- **6 GHz is empty.** The Mac's Wi-Fi may not support 6 GHz, or no 6 GHz network is in range.
