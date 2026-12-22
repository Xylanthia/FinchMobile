import Foundation

/// Live push client for the handheld's `/ws` channel, built on `URLSessionWebSocketTask`.
///
/// Why this exists: the app used to PULL the whole roster (`GET /api/devices`), which
/// could 503 under a bulk request mid-scan. Here the handheld PUSHES one small object
/// per newly-seen device; the app only ever receives. Each device is appended to the
/// on-phone log and, if high-value, raises a local notification.
@MainActor
final class WebSocketManager: NSObject, ObservableObject {
    /// Newest-first live roster for the UI.
    @Published private(set) var liveDevices: [ARIALiveDevice] = []
    @Published private(set) var isConnected = false
    @Published private(set) var statusMessage = "Idle"
    @Published private(set) var highValueCount = 0
    @Published private(set) var totalReceived = 0

    let logger = LiveSessionLogger()

    private var task: URLSessionWebSocketTask?
    private lazy var session: URLSession =
        URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    private let wsURL: URL
    private var wantConnection = false
    private var reconnectAttempts = 0

    /// Derives `ws://<host>/ws` from the app's HTTP base URL (default 192.168.4.1).
    init(baseURL: URL = URL(string: "http://192.168.4.1")!) {
        var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        comps?.scheme = (baseURL.scheme == "https") ? "wss" : "ws"
        comps?.path = "/ws"
        self.wsURL = comps?.url ?? URL(string: "ws://192.168.4.1/ws")!
        super.init()
    }

    // MARK: - Lifecycle

    func start() {
        guard !wantConnection else { return }
        wantConnection = true
        reconnectAttempts = 0
        logger.startNewSession()
        ARIANotifications.shared.resetSession()
        liveDevices.removeAll()
        highValueCount = 0
        totalReceived = 0
        connect()
    }

    func stop() {
        wantConnection = false
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        isConnected = false
        statusMessage = "Stopped"
    }

    func clear() {
        liveDevices.removeAll()
        highValueCount = 0
    }

    // MARK: - Connection

    private func connect() {
        guard wantConnection else { return }
        statusMessage = "Connecting to \(wsURL.host ?? "ARIA")…"
        let t = session.webSocketTask(with: wsURL)
        task = t
        t.resume()
        receiveLoop()
    }

    private func scheduleReconnect() {
        guard wantConnection else { return }
        isConnected = false
        reconnectAttempts += 1
        let delay = min(Double(reconnectAttempts) * 1.5, 10)
        statusMessage = "Reconnecting in \(Int(delay))s…"
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, self.wantConnection else { return }
            self.connect()
        }
    }

    // MARK: - Receive

    private func receiveLoop() {
        task?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                Task { @MainActor in
                    guard self.wantConnection else { return }
                    self.statusMessage = "Disconnected: \(error.localizedDescription)"
                    self.scheduleReconnect()
                }
            case .success(let message):
                Task { @MainActor in
                    self.handle(message)
                    self.receiveLoop()   // keep listening
                }
            }
        }
    }

    private func handle(_ message: URLSessionWebSocketTask.Message) {
        let data: Data?
        switch message {
        case .string(let text): data = text.data(using: .utf8)
        case .data(let d): data = d
        @unknown default: data = nil
        }
        guard let data, let device = decode(data) else { return }
        ingest(device)
    }

    /// Decode one device, tolerating the `hello` frame and any non-device JSON.
    private func decode(_ data: Data) -> ARIALiveDevice? {
        let decoder = JSONDecoder()
        guard let device = try? decoder.decode(ARIALiveDevice.self, from: data),
              !device.mac.isEmpty else { return nil }
        return device
    }

    private func ingest(_ device: ARIALiveDevice) {
        totalReceived += 1
        liveDevices.insert(device, at: 0)
        if liveDevices.count > 2000 { liveDevices.removeLast(liveDevices.count - 2000) } // UI cap only
        logger.append(device)                              // full log persists to disk
        if device.isHighValueTarget {
            highValueCount += 1
            ARIANotifications.shared.notifyHighValue(device)
        }
    }
}

// URLSession delegate callbacks arrive off the main actor; hop back to update @Published state.
extension WebSocketManager: URLSessionWebSocketDelegate {
    nonisolated func urlSession(_ session: URLSession,
                               webSocketTask: URLSessionWebSocketTask,
                               didOpenWithProtocol protocol: String?) {
        Task { @MainActor in
            self.isConnected = true
            self.reconnectAttempts = 0
            self.statusMessage = "Live — streaming new devices"
        }
    }

    nonisolated func urlSession(_ session: URLSession,
                               webSocketTask: URLSessionWebSocketTask,
                               didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
                               reason: Data?) {
        Task { @MainActor in
            guard self.wantConnection else { return }
            self.scheduleReconnect()
        }
    }
}
