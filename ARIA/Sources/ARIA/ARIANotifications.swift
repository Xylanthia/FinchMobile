import Foundation
import UserNotifications

/// Local notifications for high-value targets (ALPR / Body Cam / Drone) seen on the
/// live stream, so the operator is alerted even with the app backgrounded.
///
/// No server/APNs involved — these are `UNNotificationRequest`s scheduled on-device.
final class ARIANotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ARIANotifications()

    private let center = UNUserNotificationCenter.current()
    private(set) var authorized = false

    /// Call once at launch. Requests alert+sound+badge and installs the foreground
    /// presentation delegate so alerts also show while the app is open.
    func requestAuthorization() {
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
            self?.authorized = granted
        }
    }

    /// Fire an immediate local alert for a high-value device. De-duplicated per MAC so a
    /// chatty emitter doesn't spam the lock screen within a session.
    private var alertedMacs = Set<String>()

    func notifyHighValue(_ device: ARIALiveDevice) {
        guard let label = device.highValueLabel else { return }
        guard !alertedMacs.contains(device.mac) else { return }
        alertedMacs.insert(device.mac)

        let content = UNMutableNotificationContent()
        content.title = "⚠️ \(label) detected"
        content.body = "\(device.displayType) · \(device.vendor.isEmpty ? device.mac : device.vendor) · \(device.rssi) dBm"
        content.sound = .default
        // Time-sensitive surfaces through Focus modes where allowed; degrades to a
        // normal alert without the entitlement (no critical-alert entitlement needed).
        content.interruptionLevel = .timeSensitive
        content.userInfo = ["mac": device.mac, "type": device.type]

        // nil trigger = deliver now (works in background once authorized).
        let request = UNNotificationRequest(identifier: "aria-hv-\(device.mac)",
                                            content: content, trigger: nil)
        center.add(request)
    }

    /// Clear the per-session de-dup set when a new stream starts.
    func resetSession() { alertedMacs.removeAll() }

    // Show banners even when ARIA is in the foreground.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler:
                                @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }
}
