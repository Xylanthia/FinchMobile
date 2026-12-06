import SwiftUI

/// Pixel-faithful recreation of the COM6 handheld Home screen (aria_display.cpp `home()`):
/// an ARIA / RECON header, a filled OPSEC status pill, the Overview tab row, and the two
/// columns the handheld draws — CLOSEST live devices (left) and the TYPE category list with
/// live·session counts (right). Data comes from the shared coordinator; styling follows the
/// handheld theme exactly (flat 1px outlines, aria_theme.h colours).
struct ARIADisplayHome: View {
    @Environment(AppModel.self) private var app

    private var connected: Bool { app.aria.connection.state.isConnected }

    var body: some View {
        VStack(spacing: 8) {
            opsecPill
            tabRow
            HStack(alignment: .top, spacing: 8) {
                closestCard
                typeList
            }
            .frame(height: 300)
        }
        .padding(.horizontal, 10)
    }

    // MARK: Header pieces

    /// Filled, high-contrast OPSEC pill — amber when dark, green when the AP is up.
    private var opsecPill: some View {
        let dark = !connected
        return Text(connected ? "OPSEC: ACTIVE (AP ON)" : "OPSEC: DARK (AP OFF)")
            .font(.system(size: 12, weight: .bold, design: .monospaced))
            .foregroundStyle(FinchTheme.background)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background((dark ? FinchTheme.amber : FinchTheme.ok), in: Capsule())
    }

    /// Overview is the active tab; the others jump to the same destinations the handheld uses.
    private var tabRow: some View {
        HStack(spacing: 6) {
            ForEach(ARIAHomeTab.allCases) { tab in
                if tab == .overview {
                    tabChip(tab.title, active: true)
                } else {
                    NavigationLink { tab.destination } label: { tabChip(tab.title, active: false) }
                        .buttonStyle(.plain)
                }
            }
        }
    }

    private func tabChip(_ title: String, active: Bool) -> some View {
        Text(title)
            .font(.system(size: 12, weight: active ? .semibold : .regular, design: .monospaced))
            .foregroundStyle(active ? FinchTheme.accent : FinchTheme.muted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .overlay(Capsule().stroke(active ? FinchTheme.accent : FinchTheme.divider, lineWidth: 1))
    }

    // MARK: Left column — CLOSEST

    private var closestCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("CLOSEST").font(.system(size: 11, weight: .bold, design: .monospaced))
                Spacer()
                Text("dBm").font(.system(size: 10, design: .monospaced)).foregroundStyle(FinchTheme.muted)
            }
            .padding(.horizontal, 8).padding(.top, 7).padding(.bottom, 6)
            Rectangle().fill(FinchTheme.divider).frame(height: 1)
            if closest.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text(connected ? "No live devices" : "Join ARIA-Setup Wi-Fi")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(FinchTheme.muted)
                    Text(connected ? "Start a scan" : "to view live devices")
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(FinchTheme.textSecondary)
                }
                .padding(.horizontal, 8).padding(.top, 14)
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(closest) { d in
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 4) {
                                Text(d.name).font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(FinchTheme.textPrimary).lineLimit(1)
                                Spacer(minLength: 2)
                                Text(d.rssi.map { "\($0)" } ?? "—")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(d.color)
                            }
                            Text(d.subtitle)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(d.tagged ? FinchTheme.amber : FinchTheme.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8).padding(.top, 7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(FinchCardBackground())
    }

    // MARK: Right column — TYPE / category counts

    private var typeList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("TYPE").font(.system(size: 11, weight: .bold, design: .monospaced))
                Spacer()
                Text("live · sess").font(.system(size: 10, design: .monospaced)).foregroundStyle(FinchTheme.muted)
            }
            .padding(.horizontal, 8).padding(.top, 7).padding(.bottom, 6)
            Rectangle().fill(FinchTheme.divider).frame(height: 1)
            VStack(spacing: 0) {
                ForEach(categories) { cat in
                    HStack {
                        Text(cat.name).font(.system(size: 12, design: .monospaced)).foregroundStyle(cat.color)
                        Spacer()
                        Text("\(cat.live) · \(cat.session)")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(cat.live > 0 || cat.session > 0 ? cat.color : FinchTheme.textSecondary)
                    }
                    .frame(height: 18)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.top, 5)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(FinchCardBackground())
    }

    // MARK: Data projection

    private var closest: [ClosestDevice] {
        guard connected else { return [] }
        let s = app.aria.session
        var items: [ClosestDevice] = []
        for w in s.wifi {
            items.append(ClosestDevice(
                id: "wifi:" + w.id,
                name: w.ssid?.nonEmpty ?? w.vendor?.nonEmpty ?? w.mac,
                rssi: w.rssi, band: "Wi-Fi", color: FinchTheme.accent,
                tag: ARIADisplayHome.tag(for: w.category)))
        }
        for b in s.ble {
            items.append(ClosestDevice(
                id: "ble:" + b.id,
                name: b.name?.nonEmpty ?? b.vendor?.nonEmpty ?? b.address,
                rssi: b.rssi, band: "BLE", color: FinchTheme.link,
                tag: ARIADisplayHome.tag(for: b.category)))
        }
        for g in s.subghz {
            items.append(ClosestDevice(
                id: "rf:" + g.id,
                name: g.frequencyMHz.map { String(format: "%.2f MHz", $0) } ?? "Sub-GHz",
                rssi: g.rssi, band: "Sub-GHz", color: FinchTheme.amber, tag: nil))
        }
        return items
            .sorted { ($0.rssi ?? -127) > ($1.rssi ?? -127) }
            .prefix(6)
            .map { $0 }
    }

    /// Ten fixed rows, in the handheld's order and colours; counts bucketed from the
    /// overview catalog (every device counts in each category it matches).
    private var categories: [CategoryRow] {
        let now = Date()
        let records = Array(app.aria.overview.records.values)
        func count(_ keep: (ARIAOverviewCatalog.Record) -> Bool) -> (Int, Int) {
            let matched = records.filter(keep)
            let live = connected ? matched.filter {
                guard let h = $0.heardAt else { return false }
                let dt = now.timeIntervalSince(h); return dt >= 0 && dt <= 60
            }.count : 0
            return (live, matched.count)
        }
        func has(_ r: ARIAOverviewCatalog.Record, _ token: String) -> Bool { r.category.contains(token) }
        let defs: [(String, Color, (ARIAOverviewCatalog.Record) -> Bool)] = [
            ("Phones",   FinchTheme.textPrimary, { has($0, "phone") }),
            ("Computers",FinchTheme.textPrimary, { has($0, "computer") }),
            ("Wi-Fi",    FinchTheme.accent,      { $0.id.hasPrefix("wifi:") }),
            ("BLE",      FinchTheme.link,        { $0.id.hasPrefix("ble:") }),
            ("Sub-GHz",  FinchTheme.amber,       { $0.id.hasPrefix("subghz:") }),
            ("Drones",   FinchTheme.danger,      { has($0, "drone") || has($0, "remote_id") }),
            ("ALPR",     FinchTheme.alpr,        { has($0, "alpr") }),
            ("Body cam", FinchTheme.amber,       { has($0, "bodycam") || has($0, "body_cam") }),
            ("Cameras",  FinchTheme.textPrimary, { has($0, "camera") && !has($0, "alpr") }),
            ("Trackers", FinchTheme.danger,      { has($0, "tracker") }),
        ]
        return defs.map { name, color, keep in
            let (live, session) = count(keep)
            return CategoryRow(name: name, color: color, live: live, session: session)
        }
    }

    private static func tag(for category: String?) -> String? {
        guard let c = category?.lowercased() else { return nil }
        for (token, label) in [("drone", "DRONE"), ("alpr", "ALPR"), ("bodycam", "BODYCAM"),
                               ("body_cam", "BODYCAM"), ("tracker", "TRACKER"), ("camera", "CAMERA"),
                               ("phone", "PHONE"), ("computer", "PC")] where c.contains(token) {
            return label
        }
        return nil
    }

    private struct ClosestDevice: Identifiable {
        let id: String
        let name: String
        let rssi: Int?
        let band: String
        let color: Color
        let tag: String?
        var tagged: Bool { tag != nil }
        var subtitle: String { tag.map { "\(band) · \($0)" } ?? band }
    }

    private struct CategoryRow: Identifiable {
        var id: String { name }
        let name: String
        let color: Color
        let live: Int
        let session: Int
    }
}

/// Overview tab row targets, mirroring the handheld's Home tabs.
enum ARIAHomeTab: String, CaseIterable, Identifiable {
    case overview, wifi, subghz, ble, uas
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: return "Overview"
        case .wifi: return "Wi-Fi"
        case .subghz: return "Sub-GHz"
        case .ble: return "BLE"
        case .uas: return "UAS"
        }
    }
    @ViewBuilder var destination: some View {
        switch self {
        case .overview: EmptyView()
        case .wifi: ARIAWiFiView()
        case .subghz: ARIASubGHzView()
        case .ble: ARIABLEView()
        case .uas: ARIAUASView()
        }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
