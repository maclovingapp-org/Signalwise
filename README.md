<p align="center">
  <a href="https://macloving.app/apps/signalwise"><img src="docs/icon.png" width="128" height="128" alt="Signalwise app icon"></a>
</p>

<h1 align="center">Signalwise for Mac</h1>

<p align="center"><strong>See every Wi-Fi network around your Mac, which channels overlap, and what to change to make yours better.</strong></p>

<p align="center">
  <img alt="macOS: 26+" src="https://img.shields.io/badge/macOS-26%2B-1f6feb">
  <img alt="Mac: Apple silicon" src="https://img.shields.io/badge/Mac-Apple%20silicon-444">
  <img alt="License: GPL-3.0" src="https://img.shields.io/badge/License-GPL--3.0-2ea043">
  <img alt="Price: Free" src="https://img.shields.io/badge/Price-Free-8957e5">
</p>

<p align="center">
  <a href="https://macloving.app/download/signalwise"><strong>Download</strong></a> ·
  <a href="https://macloving.app/apps/signalwise">Website</a> ·
  <a href="#features">Features</a> ·
  <a href="#questions">Questions</a> ·
  <a href="https://macloving.app/support">Support</a>
</p>

A Wi-Fi analyzer for the Mac: channel charts, signal over time, a plain-language verdict on your connection and advice you can act on.

<!-- screenshot: docs/screenshot-light.png and docs/screenshot-dark.png go here once they exist -->

## What it does

Signalwise shows every Wi-Fi network around your Mac on 2.4, 5 and 6 GHz. A channel chart for each band draws every network as a shape as wide as the spectrum it uses and as tall as its signal, so a crowded channel is easy to spot. A table lists each network's channel, width, signal, noise, security, Wi-Fi generation and the maker of its access point. It all sits in one dark dashboard, with your own signal on a live gauge.

Your own connection gets a plain-language verdict, such as Fair: usable, but distance or walls cost speed. The advice says what to change, like moving to a less crowded channel, switching to 5 or 6 GHz, or upgrading old security, and every item ends with what it is based on.

Signalwise only looks. It never joins, tests or attacks a network. It scans while its window is open, at the interval you choose, and keeps results in memory for five minutes. Nothing is saved unless you export a CSV.

Use it to:

- Find the least crowded channel for your router on each band
- Understand why your Wi-Fi is slow, in plain words
- See whether moving to 5 or 6 GHz would help
- Check which nearby networks still use weak or no security
- Watch how your signal changes as you move around

## Features

- **Channel chart per band:** One chart each for 2.4, 5 and 6 GHz. Each network is a shape across the channels it occupies, as tall as its signal, with radar detection (DFS) channels marked. A colored strip below shows how busy each channel is. Hover for a readout, click to select.
- **Quietest channels, ranked:** The Channels tab shows the load on every channel in a band, lists the least crowded ones first, and tells you whether yours is a good choice.
- **Every network in one table:** Name, access point address and maker, band, channel, width, signal, noise, signal-to-noise, security, Wi-Fi generation and when it was last seen. Sort by any column, filter by band, hide faint networks, or search by name, address or maker.
- **Signal over time:** Graph the networks you select or keep in the graph, next to your own connection, over the last five minutes. Point at the graph to read every signal at that moment.
- **Your connection, explained:** Signal, noise, signal-to-noise, transmit rate, channel, band, width, security and generation, with a short verdict in plain words.
- **Advice that shows its working:** The least crowded channel per band, whether to move to 5 or 6 GHz, security to upgrade, an access point that is too far away, and more. Each item says what it is based on.
- **Details from the beacon:** Rates, spatial streams, channel widths, beamforming, 6 GHz power type, WPA versions and ciphers, protected management frames, roaming support, country, connected devices, channel load and the raw element list.
- **Gentle on your Wi-Fi:** Scans only while the window is visible, every 10, 20, 30 or 60 seconds. Background scanning is off unless you turn it on.
- **Export and menu bar:** Export the table as a CSV file, and optionally show your connection's signal in the menu bar, updated without extra scans.
- **Made for the keyboard:** Every command is in the menu bar with a shortcut: pause and resume, scan now, find, go to the table, and keep a network in the graph.

## Install

1. [Download Signalwise](https://macloving.app/download/signalwise) from macloving.app.
2. Open the disk image and drag Signalwise to Applications.
3. Open it. Signalwise checks macloving.app for updates and installs them when you agree.

The download is signed and notarized by Apple. It's free, with no Macloving account.

## Requirements

- macOS 26 or later
- A Mac with Apple silicon
- Needs a Mac with built-in Wi-Fi. The 6 GHz band shows networks only on Macs whose Wi-Fi supports it.
- Each scan pauses Wi-Fi traffic for a moment. Choose a longer interval or pause scanning during calls.

### Permissions

| Permission | Why |
| --- | --- |
| Location | Asked only when you choose to show network names, in the welcome screens or later. macOS reveals Wi-Fi names, addresses and beacon details only to apps with Location access. Without it you still see every network's channel, width and signal, with names hidden. |

## Privacy

- **Network:** Signalwise makes no network connections of its own. The only network use is the app's update check and Report a Problem, when you send a report.
- **Your data:** Location access is used only so macOS shows network names: Signalwise never reads, stores or sends your position. Scan results stay in memory for five minutes and are written to disk only when you export a CSV. Logs contain counts and timings, never network names or addresses. No analytics.

Read the full [privacy policy](https://macloving.app/privacy).

## Questions

### Why does Signalwise ask for Location?

macOS shows Wi-Fi names and access point details only to apps with Location access. Signalwise never reads, stores or sends your position, and works without it, with names hidden.

### Will it slow down my Wi-Fi?

Each scan pauses Wi-Fi traffic for a moment. Signalwise scans only while its window is visible, every 20 seconds by default, and you can pick a longer interval or pause scanning.

### Can it connect to or test other networks?

No. Signalwise only reads what the Mac already hears. It never joins, tests or attacks a network.

### Why is the 6 GHz chart empty?

Either your Mac's Wi-Fi does not support 6 GHz, or no 6 GHz network is in range.

## Build from source

You need Xcode 27 or later.

```bash
git clone https://github.com/maclovingapp-org/Signalwise.git
cd Signalwise
open Signalwise.xcodeproj
```

Pick the **Signalwise** scheme, choose your own team under Signing & Capabilities, and press Run.

[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) explains how the code is laid out and tested.

## Help and contributing

- Found a bug or have an idea? [Open an issue](https://github.com/maclovingapp-org/Signalwise/issues).
- Want to send a change? Read [CONTRIBUTING.md](CONTRIBUTING.md) first.
- Found a security problem? Please report it privately. [SECURITY.md](SECURITY.md) explains how.

## More free Mac apps from Macloving

- [BrowserPick](https://github.com/maclovingapp-org/BrowserPick): The right browser for every link.
- [Clonewell](https://github.com/maclovingapp-org/Clonewell): Keeps a complete, verified copy of your Mac on another disk, up to date on a schedule and simple to restore.
- [Crossmount](https://github.com/maclovingapp-org/Crossmount): Read and write Windows and Linux disks on your Mac, right in Finder.
- [Edgehop](https://github.com/maclovingapp-org/Edgehop): Use one keyboard and mouse for your Mac and the PC beside it, moving the pointer across the shared screen edge.

See [all apps](https://macloving.app/apps).

## License

Signalwise is released under the [GPL-3.0 license](LICENSE). Third-party parts keep their own licenses.

The Macloving and Signalwise names, logos and icons are not covered by that license. Please use your own if you publish a changed version.

© 2026 Macloving, a Space Cherries LLC product.
