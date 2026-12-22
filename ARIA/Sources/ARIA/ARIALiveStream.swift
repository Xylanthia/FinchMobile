import Foundation

/// One device as pushed over the handheld's `/ws` live channel. This is the small
/// per-device object the firmware broadcasts the instant a new MAC/emitter is first
/// seen — deliberately minimal (no roster pull), which is what fixed the 503s.
///
/// Firmware payload: `{"mac","rssi","type","vendor","band","ts"}`. The handheld also
/// sends a one-off `{"event":"hello",...}` frame on connect, which decodes with a nil
/// `mac` and is dropped by the manager.
struct ARIALiveDevice: Identifiable, Codable, Hashable {
    let mac: String
    let rssi: Int
    let type: String
    let vendor: String
    let band: String
    /// Handheld uptime in ms when first seen (firmware `millis()`), not wall-clock.
    let ts: Int
    /// When this phone received it (set on decode, not sent by the firmware).
    var receivedAt: Date = Date()

    enum CodingKeys: String, CodingKey { case mac, rssi, type, vendor, band, ts }

    /// Stable within a session: a MAC can reappear across reboots (ts resets), so key on both.
    var id: String { "\(mac)#\(ts)" }

    /// High-value operator alert classes. Matches the firmware threat subtype strings
    /// ("ALPR camera", "Body / fleet camera", "Drone ...") case-insensitively.
    var isHighValueTarget: Bool { highValueLabel != nil }

    var highValueLabel: String? {
        let t = type.lowercased()
        if t.contains("alpr") || t.contains("license plate") { return "ALPR" }
        if t.contains("body") && t.contains("cam") { return "Body Cam" }
        if t.contains("body / ") || t.contains("fleet camera") { return "Body Cam" }
        if t.contains("drone") || t.contains("uas") || t.contains("uav") { return "Drone" }
        return nil
    }

    var displayType: String { type.isEmpty ? band.uppercased() : type }
}
