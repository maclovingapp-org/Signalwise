import SignalwiseCore
import SwiftUI

/// Everything the selected network's beacon says, decoded into plain sections.
struct NetworkInspector: View {
    let model: AppModel

    var body: some View {
        if let network = model.detailNetwork {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    header(network)
                    section("Radio", rows: radio(network))
                    if let beacon = network.beacon {
                        section("Capabilities", rows: capabilities(network, beacon))
                        section("Security", rows: security(network, beacon))
                        section("Roaming and management", rows: roaming(beacon))
                        section("Regulatory and load", rows: regulatory(network, beacon))
                        elements(beacon)
                    } else {
                        PanelMessage(glyph: .location, title: "Beacon details need Location access",
                                     message: model.namesRevealed
                                        ? "macOS didn't share this network's beacon."
                                        : "macOS shares beacons, names and addresses only with apps that have Location access. Signalwise never reads your location.") {
                            if !model.namesRevealed {
                                Button(model.location.status == .notDetermined ? "Show Names" : "Open Location Settings") {
                                    model.location.requestOrOpenSettings()
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Metrics.tilePadding)
                .padding(.top, 2)
                .padding(.bottom, Metrics.tilePadding)
            }
        } else {
            PanelMessage(glyph: .details, title: "No network selected",
                         message: "Select a network in the table or on the chart to see what its beacons say.")
        }
    }

    private func header(_ network: NetworkRecord) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.s) {
                Swatch(color: Palette.network(network.colorIndex), size: 11, filled: model.isPinned(network.id))
                Text(network.displayName).type(.title).foregroundStyle(Palette.ink).lineLimit(2)
                    .textSelection(.enabled)
            }
            Text([network.address, network.isRandomizedAddress ? "Randomised address, no maker" : network.maker]
                    .compactMap { $0 }.joined(separator: " · "))
                .type(.caption).foregroundStyle(Palette.ink2).textSelection(.enabled)
            trend(network).padding(.top, Space.s)
            Button(model.isPinned(network.id) ? "Remove from Graph" : "Keep in Graph") {
                if !model.selection.contains(network.id) { model.select(network.id) }
                model.togglePinSelection()
            }
            .buttonStyle(PillButtonStyle(compact: true))
            .padding(.top, Space.s)
        }
        .accessibilityElement(children: .contain)
    }

    /// The signal now, how it moved over the recorded minutes, and the recent readings as capsules.
    private func trend(_ network: NetworkRecord) -> some View {
        let samples = model.history.samples(for: network.id)
        let change = Format.change(samples)
        return HStack(alignment: .bottom, spacing: Space.m) {
            VStack(alignment: .leading, spacing: 1) {
                Overline(text: "Signal")
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Format.dBm(network.rssi)).type(.hero).foregroundStyle(Palette.ink)
                    Text("dBm").type(.caption).foregroundStyle(Palette.ink2)
                }
                if let change {
                    HStack(spacing: 5) {
                        Text(change.text).type(.axis, weight: .semibold)
                            .foregroundStyle(change.value > 0 ? Palette.good : change.value < 0 ? Palette.bad : Palette.ink2)
                        Text(change.span).type(.caption).foregroundStyle(Palette.ink3)
                    }
                }
            }
            .fixedSize()
            SignalCapsules(values: samples.map(\.rssi), color: Palette.network(network.colorIndex))
                .frame(maxWidth: .infinity)
                .frame(height: 58)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Signal \(Format.dBmUnit(network.rssi).replacingOccurrences(of: "\u{2212}", with: "minus "))")
        .accessibilityValue(change.map { "\($0.value > 0 ? "up" : $0.value < 0 ? "down" : "unchanged") \(abs($0.value)) decibels \($0.span)" } ?? "")
    }

    private func radio(_ network: NetworkRecord) -> [(String, String)] {
        let p = network.placement
        var rows: [(String, String)] = [
            ("Band", p.band.name),
            ("Primary channel", "\(p.primary) (\(Format.mhz(p.primaryFrequency)))"),
            ("Width", network.beacon?.isEightyPlusEighty == true ? "80+80 MHz" : p.width.name),
        ]
        if p.width > .mhz20 { rows.append(("Centre channel", "\(p.center) (\(Format.mhz(p.centerFrequency)))")) }
        rows.append(("Spans", "\(Format.mhz(p.lowerFrequency)) to \(Format.mhz(p.upperFrequency))"))
        if p.band.isDFS(channel: p.primary) { rows.append(("Radar detection", "Required (DFS channel)")) }
        rows.append(("Signal", "\(Format.dBmUnit(network.rssi)), \(network.signalQuality.name)"))
        rows.append(("Noise", Format.dBmUnit(network.noise)))
        rows.append(("Signal to noise", network.snr.map { "\($0) dB" } ?? "–"))
        if let interval = network.observation.beaconInterval { rows.append(("Beacon interval", "\(interval) TU")) }
        if let dtim = network.beacon?.dtimPeriod { rows.append(("DTIM period", "\(dtim)")) }
        rows.append(("First seen", Format.time(network.firstSeen)))
        rows.append(("Last seen", Format.time(network.lastSeen)))
        return rows
    }

    private func capabilities(_ network: NetworkRecord, _ beacon: BeaconInfo) -> [(String, String)] {
        var rows: [(String, String)] = []
        if let generation = network.generation { rows.append(("Generation", "\(generation.name) (\(generation.standard))")) }
        if let streams = beacon.spatialStreams { rows.append(("Spatial streams", "\(streams)")) }
        if let rate = network.maxRate { rows.append(("Highest rate", Format.rate(rate))) }
        if !beacon.supportedRates.isEmpty {
            rows.append(("Legacy rates", beacon.supportedRates.map { $0.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int($0))" : "\($0)" }.joined(separator: ", ") + " Mb/s"))
        }
        if !beacon.basicRates.isEmpty {
            rows.append(("Required rates", beacon.basicRates.map { $0.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int($0))" : "\($0)" }.joined(separator: ", ") + " Mb/s"))
        }
        var widths = ["20"]
        if beacon.supports40MHz || network.placement.width >= .mhz40 { widths.append("40") }
        if beacon.hasVHT || (beacon.hasHE && network.band != .ghz2_4) { widths.append("80") }
        if beacon.supports160MHz { widths.append("160") }
        if network.placement.width == .mhz320 { widths.append("320") }
        rows.append(("Channel widths", widths.joined(separator: ", ") + " MHz"))
        var extras: [String] = []
        if beacon.shortGuardInterval { extras.append("Short guard interval") }
        if beacon.suBeamformer { extras.append("Beamforming") }
        if beacon.muBeamformer { extras.append("MU-MIMO") }
        if beacon.targetWakeTime { extras.append("Target wake time") }
        if beacon.wmm { extras.append("WMM") }
        if !extras.isEmpty { rows.append(("Features", extras.joined(separator: ", "))) }
        if let color = beacon.bssColor { rows.append(("BSS colour", "\(color)")) }
        if let power = beacon.sixGHzPowerType { rows.append(("6 GHz power", power)) }
        return rows
    }

    private func security(_ network: NetworkRecord, _ beacon: BeaconInfo) -> [(String, String)] {
        var rows: [(String, String)] = [("Security", network.security.name)]
        if !beacon.wpaVersions.isEmpty { rows.append(("WPA versions", beacon.wpaVersions.joined(separator: ", "))) }
        let info = beacon.rsn ?? beacon.wpa
        if let info {
            rows.append(("Authentication", info.akmSuites.map(\.name).joined(separator: ", ")))
            rows.append(("Encryption", info.pairwiseCiphers.map(\.name).joined(separator: ", ")))
            if let group = info.groupCipher { rows.append(("Group encryption", group.name)) }
        }
        if let rsn = beacon.rsn {
            rows.append(("Protected management", rsn.mfpRequired ? "Required" : rsn.mfpCapable ? "Offered" : "Off"))
        }
        if beacon.requiresSAEH2E { rows.append(("WPA3 password exchange", "Hash-to-element only")) }
        if beacon.oweTransition { rows.append(("Enhanced Open", "Transition mode")) }
        if beacon.wps { rows.append(("WPS", "On")) }
        return rows
    }

    private func roaming(_ beacon: BeaconInfo) -> [(String, String)] {
        var rows: [(String, String)] = [
            ("802.11k", beacon.radioMeasurement ? (beacon.neighborReport ? "Yes, with neighbour reports" : "Yes") : "No"),
            ("802.11r", beacon.roamingStandards.contains("802.11r") ? (beacon.fastTransitionOverDS ? "Yes, also over the wired side" : "Yes") : "No"),
            ("802.11v", beacon.bssTransition ? "Yes" : "No"),
        ]
        if let domain = beacon.mobilityDomain { rows.append(("Mobility domain", String(format: "%04X", domain))) }
        if beacon.interworking || beacon.hotspot20 { rows.append(("Passpoint", beacon.hotspot20 ? "Hotspot 2.0" : "Interworking")) }
        if beacon.multipleBSSID { rows.append(("Multiple networks", "One radio, several names")) }
        return rows
    }

    private func regulatory(_ network: NetworkRecord, _ beacon: BeaconInfo) -> [(String, String)] {
        var rows: [(String, String)] = []
        if let code = beacon.countryCode ?? network.observation.countryCode {
            let name = Locale.current.localizedString(forRegionCode: code) ?? code
            rows.append(("Country", "\(name) (\(code))" + (beacon.countryEnvironment.map { ", \($0.lowercased())" } ?? "")))
        }
        if let stations = beacon.stationCount { rows.append(("Devices connected", "\(stations)")) }
        if let utilization = beacon.channelUtilization { rows.append(("Channel busy", Format.percent(utilization))) }
        return rows
    }

    private func section(_ title: String, rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Overline(text: title).accessibilityAddTraits(.isHeader).padding(.bottom, 4)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                Rule()
                HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                    Text(row.0).type(.caption).foregroundStyle(Palette.ink2)
                        .frame(width: 112, alignment: .leading)
                    Text(row.1).type(.caption, weight: .medium).foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .padding(.vertical, 5)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func elements(_ beacon: BeaconInfo) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Overline(text: "Beacon elements").accessibilityAddTraits(.isHeader).padding(.bottom, 4)
            ForEach(beacon.elements) { element in
                Rule()
                HStack(spacing: Space.s) {
                    Text(element.extensionID.map { "255.\($0)" } ?? "\(element.elementID)")
                        .type(.axis).foregroundStyle(Palette.ink3).frame(width: 46, alignment: .leading)
                    Text(element.name).type(.caption).foregroundStyle(Palette.ink)
                    Spacer()
                    Text("\(element.length) B").type(.axis).foregroundStyle(Palette.ink3)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
            if beacon.isTruncated {
                Text("The beacon data ends early; later elements are missing.").type(.caption).foregroundStyle(Palette.warn).padding(.top, 4)
            }
        }
    }
}
