import SwiftUI

/// Live vs boot-session scope for the Wi-Fi and BLE lists. Session = every device the
/// handheld saw since it booted, including ones that stopped transmitting.
enum ARIADeviceScope: String, CaseIterable, Identifiable {
    case live = "Live", session = "Session"
    var id: String { rawValue }
}

struct ARIADeviceScopePicker: View {
    @Environment(AppModel.self) private var app
    @Binding var scope: ARIADeviceScope
    let source: ARIALogSource
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Scope", selection: $scope) {
                ForEach(ARIADeviceScope.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(scope == .live
                 ? "\(app.aria.history.liveCount(source).formatted()) heard in the last \(Int(ARIAHistory.liveWindow)) s"
                 : "\(app.aria.history.total(source).formatted()) seen since the handheld booted · kept until reboot or Clear session")
                .font(.caption2).foregroundStyle(FinchTheme.textSecondary)
        }
        .listRowBackground(FinchTheme.surface)
    }
}

@MainActor
extension ARIADeviceScope {
    func includes(_ app: AppModel, _ source: ARIALogSource, _ id: String) -> Bool {
        self == .session || (app.aria.connection.state.isConnected && app.aria.history.isLive(source, id))
    }
}

/// Clears the handheld's boot-session device memory (live devices reappear as heard).
struct ARIAClearSessionButton: View {
    @Environment(AppModel.self) private var app
    @State private var confirming = false
    @State private var status: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(role: .destructive) { confirming = true } label: {
                Label("Clear session", systemImage: "trash")
            }
            .confirmationDialog("Forget every device the handheld saw this boot?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Clear session", role: .destructive) {
                    Task {
                        do {
                            try await app.aria.client.clearDeviceSession()
                            status = "Handheld session cleared. Devices still in range reappear as they are heard."
                        } catch {
                            status = error.localizedDescription
                        }
                    }
                }
            }
            if let status { Text(status).font(.caption2).foregroundStyle(FinchTheme.textSecondary) }
        }
        .listRowBackground(FinchTheme.surface)
    }
}

/// "Intelligence" for one Wi-Fi/BLE device. Runs the handheld's per-device intelligence
/// pages (the same ones as the hardware Intelligence button). They work for session
/// devices that are no longer live: page 0 always carries the handheld's logged session
/// record (MAC, vendor, first/last seen, highest RSSI, type). OSINT lookups below open in
/// the browser only when tapped; nothing is sent anywhere automatically.
struct ARIADeviceIntelView: View {
    @Environment(AppModel.self) private var app
    let band: String            // "wifi" | "ble"
    let address: String
    var ssid: String? = nil
    var vendor: String? = nil
    var bssid: String? = nil

    @State private var outputs: [Int: String] = [:]
    @State private var loading: Set<Int> = []
    @State private var expanded: Set<Int> = [0]

    private var pages: [String] {
        band == "ble"
            ? ["Identity", "Services", "Manufacturer", "Capabilities", "Beacon decode", "Signal activity", "Changes", "Saved evidence", "Capture health"]
            : ["Identity", "Security / PMF", "Capabilities", "Relationships", "Signal activity", "Channel activity", "EAPOL progress", "Saved evidence", "Changes"]
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Text(address).font(FinchTheme.mono).foregroundStyle(FinchTheme.cyan).finchCopyable(address)
                    Spacer()
                    ARIARangeTag(source: band == "ble" ? .ble : .wifi, id: address)
                }
                if !app.aria.connection.state.isConnected {
                    Text("Not connected to ARIA-Setup. Handheld intelligence needs the AP; stored fields and OSINT links still work.")
                        .font(.caption2).foregroundStyle(FinchTheme.warn)
                }
            }
            .listRowBackground(FinchTheme.surface)

            Section("Handheld intelligence") {
                ForEach(pages.indices, id: \.self) { page in
                    DisclosureGroup(isExpanded: Binding(
                        get: { expanded.contains(page) },
                        set: { open in
                            if open { expanded.insert(page); if outputs[page] == nil { load(page) } } else { expanded.remove(page) }
                        })) {
                        if loading.contains(page) {
                            ProgressView().controlSize(.small)
                        } else if let text = outputs[page] {
                            Text(text).font(FinchTheme.monoSmall).foregroundStyle(FinchTheme.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading).finchCopyable(text)
                            Button("Refresh") { load(page) }.font(.caption)
                        }
                    } label: {
                        Text(pages[page]).font(.subheadline)
                    }
                }
            }
            .listRowBackground(FinchTheme.surface)

            Section("OSINT lookups") {
                ForEach(osintLinks, id: \.label) { link in
                    Link(destination: link.url) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(link.label).font(.subheadline)
                            Text(link.note).font(.caption2).foregroundStyle(FinchTheme.textSecondary)
                        }
                    }
                }
                if randomized {
                    Text("Locally administered (randomized) address: registry and WiGLE lookups by MAC will not identify the device.")
                        .font(.caption2).foregroundStyle(FinchTheme.warn)
                }
            }
            .listRowBackground(FinchTheme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(FinchTheme.background)
        .navigationTitle("Intelligence")
        .navigationBarTitleDisplayMode(.inline)
        .task { if outputs[0] == nil { load(0) } }
    }

    private func load(_ page: Int) {
        guard !loading.contains(page) else { return }
        loading.insert(page)
        Task {
            let text: String
            do {
                text = try await app.aria.client.intelligence(band: band, target: address, page: page)
            } catch {
                text = "Unavailable: \(error.localizedDescription)"
            }
            outputs[page] = text
            loading.remove(page)
        }
    }

    private var randomized: Bool {
        let hex = address.filter(\.isHexDigit)
        guard hex.count >= 2, let first = UInt8(hex.prefix(2), radix: 16) else { return false }
        return first & 0x02 != 0
    }

    private struct OSINTLink { let label: String; let note: String; let url: URL }

    private var osintLinks: [OSINTLink] {
        func q(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s }
        var links: [OSINTLink] = []
        let oui = String(address.uppercased().filter(\.isHexDigit).prefix(6))
        if oui.count == 6, let u = URL(string: "https://maclookup.app/search/result?mac=\(q(address))") {
            links.append(OSINTLink(label: "MAC vendor registry", note: "IEEE OUI \(oui) owner", url: u))
        }
        if band == "wifi" {
            let net = bssid ?? address
            if let u = URL(string: "https://wigle.net/search?netid=\(q(net))") {
                links.append(OSINTLink(label: "WiGLE: BSSID \(net)", note: "Where this access point has been mapped", url: u))
            }
            if let ssid, !ssid.isEmpty, let u = URL(string: "https://wigle.net/search?ssid=\(q(ssid))") {
                links.append(OSINTLink(label: "WiGLE: SSID \"\(ssid)\"", note: "Networks with this name", url: u))
            }
        } else if let u = URL(string: "https://wigle.net/search?netid=\(q(address))") {
            links.append(OSINTLink(label: "WiGLE: Bluetooth \(address)", note: "Bluetooth sightings of this address", url: u))
        }
        if let vendor, !vendor.isEmpty, let u = URL(string: "https://www.google.com/search?q=\(q("\"\(vendor)\" device"))") {
            links.append(OSINTLink(label: "Web search: \(vendor)", note: "Vendor background", url: u))
        }
        return links
    }
}

/// AP OPSEC (Stealth Mode). The phone talks to the handheld only through its AP, so the app
/// can take the handheld dark but cannot bring it back: AP ON is done on the handheld
/// (Home OPSEC pill, or More > System > AP OPSEC).
struct ARIAOpsecCard: View {
    @Environment(AppModel.self) private var app
    @AppStorage("aria.opsec.darkCommandedAt") private var darkCommandedAt: Double = 0
    @State private var confirming = false
    @State private var error: String?

    private var connected: Bool { app.aria.connection.state.isConnected }
    /// Dark = this app sent the command and has not reached the AP since.
    private var dark: Bool { !connected && darkCommandedAt > 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(connected ? "OPSEC: ACTIVE (AP ON)" : dark ? "OPSEC: DARK (AP OFF)" : "OPSEC: AP NOT REACHABLE")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(connected ? Color.green : dark ? Color.orange : Color.gray, in: Capsule())
                Spacer()
                Toggle("AP OPSEC (Stealth Mode)", isOn: Binding(
                    get: { connected },
                    set: { on in if !on { confirming = true } }))
                    .labelsHidden()
                    .disabled(!connected)
            }
            Text("AP OPSEC (Stealth Mode) · OFF shuts the SoftAP down; capture keeps logging to SD. Turn the AP back ON on the handheld.")
                .font(.caption2).foregroundStyle(FinchTheme.textSecondary)
            if let error { Text(error).font(.caption2).foregroundStyle(FinchTheme.warn) }
        }
        .onChange(of: connected) { _, now in if now { darkCommandedAt = 0 } }
        .confirmationDialog("Go dark? The AP shuts down and this phone loses the handheld until AP OPSEC is turned back on at the device.",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("Go dark (AP OFF)", role: .destructive) {
                Task {
                    do {
                        try await app.aria.client.omni("./aria opsec dark")
                        darkCommandedAt = Date().timeIntervalSince1970
                        error = nil
                    } catch {
                        self.error = error.localizedDescription
                    }
                }
            }
        }
    }
}

/// Handheld screen settings, sent as `./aria display …` commands. The handheld keeps them
/// in its own storage; the pickers show what this app last sent.
struct ARIAHandheldDisplayCard: View {
    @Environment(AppModel.self) private var app
    @AppStorage("aria.display.mode") private var mode = "standard"
    @AppStorage("aria.display.brightness") private var brightness = 100
    @AppStorage("aria.display.accent") private var accent = "Violet"
    @State private var status: String?
    @State private var expanded = false

    private static let modes: [(String, String)] = [("standard", "Standard"), ("daylight", "Daylight"),
                                                    ("nvis", "NVIS Green"), ("night", "Night Red")]
    private static let levels = [100, 70, 45, 25, 12, 6]
    private static let accents = ["Cyan", "Violet", "Amber", "OD Green", "Coyote", "Ranger Green",
                                  "Tan 499", "Safety Yellow", "White"]

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                // Mode re-skins this app (and sends to the handheld when connected), so it stays
                // enabled even offline — the phone matches the handheld's mode either way.
                Picker("Mode", selection: $mode) {
                    ForEach(Self.modes, id: \.0) { Text($0.1).tag($0.0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: mode) { _, new in if app.aria.connection.state.isConnected { send("./aria display mode \(new)") } }
                Group {
                    Picker("Brightness", selection: $brightness) {
                        ForEach(Self.levels, id: \.self) { Text("\($0)%").tag($0) }
                    }
                    .onChange(of: brightness) { _, new in send("./aria display brightness \(new)") }
                    Picker("Accent", selection: $accent) {
                        ForEach(Self.accents, id: \.self) { Text($0).tag($0) }
                    }
                    .onChange(of: accent) { _, new in send("./aria display accent \(new)") }
                }
                .disabled(!app.aria.connection.state.isConnected)
                Text("Mode (Standard / Daylight / NVIS Green / Night Red) recolors this app to match the handheld. Night modes keep their own brightness; Night Red is not NVG-compatible — use NVIS Green with night vision.")
                    .font(.caption2).foregroundStyle(FinchTheme.textSecondary)
                if let status { Text(status).font(.caption2).foregroundStyle(FinchTheme.textSecondary) }
            }
        } label: {
            Text("HANDHELD DISPLAY").font(.system(size: 11, weight: .semibold, design: .monospaced))
        }
    }

    private func send(_ command: String) {
        Task {
            do {
                try await app.aria.client.omni(command)
                status = "Sent: \(command.replacingOccurrences(of: "./aria display ", with: ""))"
            } catch {
                status = error.localizedDescription
            }
        }
    }
}
