import Foundation

/// Local-AP HTTP client for the ARIA handheld. No cloud relay, no pairing — talks straight
/// to the device over the ARIA-Setup Wi-Fi AP (default 192.168.4.1), same trust boundary as
/// standing in front of it (spec §1, §1.6).
final class ARIAClient {
    struct Failure: LocalizedError {
        var message: String
        var statusCode: Int?
        var errorDescription: String? { message }
    }

    /// Default AP gateway. Overridable if the device enumerates a different IP.
    var baseURL: URL

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral   // offline-first, nothing persisted
        // A 50-device page takes the handheld 3-5 s to build while it is scanning.
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = [
            "User-Agent": "ARIA-iOS/1.0",
            "Accept": "application/json"
        ]
        return URLSession(configuration: config)
    }()

    init(baseURL: URL = URL(string: "http://192.168.4.1")!) {
        self.baseURL = baseURL
    }

    private func url(_ path: String) -> URL {
        if path.hasPrefix("http://") || path.hasPrefix("https://"), let u = URL(string: path) {
            return u
        }
        return URL(string: path, relativeTo: baseURL) ?? baseURL
    }

    // MARK: - Reachability probe (§2)

    /// Cheap liveness check distinct from "not on ARIA network".
    func ping() async -> Bool {
        var req = URLRequest(url: url("/info/gui"))
        req.httpMethod = "GET"
        do {
            let (_, resp) = try await session.data(for: req)
            return (resp as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    // MARK: - Raw GET

    func getData(_ path: String) async throws -> Data {
        var req = URLRequest(url: url(path))
        req.httpMethod = "GET"
        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw Failure(message: "HTTP \(code) for \(path)", statusCode: code)
            }
            return data
        } catch let f as Failure {
            throw f
        } catch {
            throw Failure(message: error.localizedDescription, statusCode: nil)
        }
    }

    func get<T: Decodable>(_ path: String, as type: T.Type) async throws -> T {
        let data = try await getData(path)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw Failure(message: "decode failed for \(path): \(error)", statusCode: nil)
        }
    }

    // MARK: - Session export (full dump, §1 — parsed resiliently in §4)

    func fetchSessionExport() async throws -> ARIASessionExport {
        // Export data_ref/output_ref strings are JSON pointers, not HTTP routes.
        // /api/export enters download mode and pauses scanning, so never poll it.
        // Every poll: live devices only (small). The rest of the boot session is swept a few
        // pages per poll by the coordinator (fetchSessionPages).
        let devices = try await fetchDevicesPaged(scope: "live")
        var root: [String: Any] = ["session": devices, "schema": "finch.aria.live.v1"]
        var warnings: [String] = []
        for (key, endpoint) in [("subghz_live", "/api/subghz/raw?n=50"), ("capabilities", "/api/capabilities")] {
            do {
                root[key] = try ARIAJSONResponse.object(try await getData(endpoint), endpoint: endpoint)
            } catch {
                warnings.append(error.localizedDescription)
            }
        }
        root["poll_warnings"] = warnings
        let snapshot = try ARIAJSONResponse.session(root)
        return snapshot
    }

    /// Page size for /api/devices. The handheld serializes one page at a time, so its RAM
    /// use is bounded by this, not by how many devices the boot session has seen.
    static let devicePageSize = 50
    /// Same-page retries after HTTP 503 (handheld busy / short on memory), 2 s apart.
    static let busyRetryLimit = 10

    /// GET /api/devices?page=N&limit=50 for every page of the handheld's boot session (live
    /// and no-longer-live devices). A 503 waits 2 s and retries the SAME page; nothing already
    /// collected is discarded. If retries run out this throws, and the caller keeps the list
    /// it already has. Firmware without paging answers page 1 with its whole roster, which is
    /// used as-is.
    func fetchDevicesPaged(scope: String = "live", startPage: Int = 1, maxPages: Int = .max) async throws -> [String: Any] {
        var first: [String: Any]?
        var all: [[String: Any]] = []
        var seen = Set<String>()
        var page = startPage
        var pages = startPage
        var fetched = 0
        repeat {
            let path = "/api/devices?page=\(page)&limit=\(Self.devicePageSize)&scope=\(scope)"
            var attempt = 0
            var response: [String: Any]?
            while response == nil {
                do {
                    response = try ARIAJSONResponse.object(try await getData(path), endpoint: path)
                } catch let f as Failure where (f.statusCode == 503 || f.statusCode == nil) && attempt < Self.busyRetryLimit {
                    // 503 = handheld busy / low on memory. statusCode == nil = a transient
                    // network drop over the AP (timeout, connection lost). Both retry the SAME
                    // page so a flaky link can't abort the whole sweep — which previously left
                    // the roster capped at whatever pages loaded before the drop (~100 = 2 pages).
                    attempt += 1
                    try await Task.sleep(nanoseconds: f.statusCode == 503 ? 2_000_000_000 : 1_000_000_000)
                }
            }
            guard let body = response, let rows = body["devices"] as? [[String: Any]] else {
                throw ARIAJSONResponse.Failure(message: "\(path): missing devices array")
            }
            if first == nil { first = body }
            for row in rows {
                // A device first seen between page reads can shift the order by one; never
                // keep the same device twice.
                let key = "\(row["band"] as? String ?? ""):\((row["mac"] as? String ?? "").uppercased())"
                if seen.insert(key).inserted { all.append(row) }
            }
            guard body["page"] != nil else { break }   // legacy firmware: one-shot roster
            pages = ARIAHistoryCodec.int(body["pages"]) ?? page
            page += 1
            fetched += 1
        } while page <= pages && fetched < maxPages
        var merged = first ?? [:]
        merged["devices"] = all
        merged["returned"] = all.count
        merged["paged_fetch"] = ["pages": pages, "page_size": Self.devicePageSize, "scope": scope,
                                 "next_page": page <= pages ? page : 0]
        return merged
    }

    /// A few pages of the handheld's non-live session devices, normalized like a live snapshot.
    /// Returns the snapshot and the next page to ask for (0 = sweep complete).
    func fetchSessionPages(from page: Int, maxPages: Int) async throws -> (ARIASessionExport, Int) {
        let devices = try await fetchDevicesPaged(scope: "session", startPage: page, maxPages: maxPages)
        let next = ((devices["paged_fetch"] as? [String: Any])?["next_page"] as? Int) ?? 0
        let snapshot = try ARIAJSONResponse.session(["session": devices, "schema": "finch.aria.live.v1"])
        return (snapshot, next)
    }

    /// POST /api/session/clear — forget every device the handheld saw this boot.
    func clearDeviceSession() async throws {
        var req = URLRequest(url: url("/api/session/clear"))
        req.httpMethod = "POST"
        let (_, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw Failure(message: "HTTP \(code) for /api/session/clear", statusCode: code) }
    }

    /// One page (0-8) of the handheld's per-device intelligence report. Works for devices
    /// that are no longer live: the handheld answers from its boot-session record.
    func intelligence(band: String, target: String, page: Int) async throws -> String {
        Self.omniOutput(try await omni("./aria intel \(band) \(target) \(page)"))
    }

    func fetchSummary() async throws -> ARIASessionSummary {
        let root = try ARIAJSONResponse.object(try await getData("/api/ping"), endpoint: "/api/ping")
        return ARIASessionSummary(uptimeSeconds: (root["uptime_ms"] as? Int).map { $0 / 1000 },
                                  heapFree: root["heap_free"] as? Int)
    }

    // MARK: - Fire a control (§1.5 / §1.6)

    /// Fire a registry action's command over the AP. Result is the device's response body.
    /// On AP drop mid-flight the caller treats the outcome as UNKNOWN — never assume success.
    @discardableResult
    func fire(_ action: ARIAAction) async throws -> Data {
        try await omni(action.command ?? action.name)
    }

    /// Run one omni command line. Throws (statusCode 409) when the handheld answers ok:false.
    @discardableResult
    func omni(_ command: String) async throws -> Data {
        guard !command.isEmpty else {
            throw Failure(message: "action has no command", statusCode: nil)
        }
        // The handheld's command endpoint is /api/omni?cmd= (there is no /api/cmd).
        var components = URLComponents(url: url("/api/omni"), resolvingAgainstBaseURL: true)
        components?.queryItems = [URLQueryItem(name: "cmd", value: command)]
        guard let target = components?.url else { throw Failure(message: "bad command", statusCode: nil) }
        let data = try await getData(target.absoluteString)
        if let reply = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], reply["ok"] as? Bool == false {
            throw Failure(message: reply["output"] as? String ?? "handheld rejected the command", statusCode: 409)
        }
        return data
    }

    /// GET /api/tools — the handheld's control registry (groups and their actions).
    func fetchTools() async throws -> [ARIAMode] {
        let root = try ARIAJSONResponse.object(try await getData("/api/tools"), endpoint: "/api/tools")
        return (root["groups"] as? [[String: Any]] ?? []).compactMap { group in
            guard let name = group["name"] as? String else { return nil }
            return ARIAMode(name: name, command: group["id"] as? String, actions: ARIAAction.forGroup(group))
        }
    }

    // MARK: - Sub-GHz replay (rf_subghz.cpp subghzTxCommand)
    //
    // /api/subghz/raw only READS a capture; it never transmits. Transmission is the handheld's
    // two-step gate: `subghz tx prepare-sequence <seq>` pins the sample and returns an 8-hex
    // token, then `subghz tx confirm <token>` (within 60 s) sends it once at -30 dBm.

    struct ReplayPreparation: Equatable {
        var token: String
        var frequencyMHz: Double?
        var pulseCount: Int?
        var summary: String          // the handheld's own text, up to the raw HEX dump
        var preparedAt = Date()
    }

    static func omniOutput(_ data: Data) -> String {
        let reply = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return reply?["output"] as? String ?? String(decoding: data.prefix(2000), as: UTF8.self)
    }

    func prepareSubGHzReplay(sequence: Int) async throws -> ReplayPreparation {
        let text = Self.omniOutput(try await omni("subghz tx prepare-sequence \(sequence)"))
        func capture(_ pattern: String) -> String? {
            guard let re = try? NSRegularExpression(pattern: pattern),
                  let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let r = Range(m.range(at: 1), in: text) else { return nil }
            return String(text[r])
        }
        guard let token = capture("tx confirm ([0-9A-Fa-f]{8})") else {
            throw Failure(message: text.isEmpty ? "handheld returned no replay token" : text, statusCode: 409)
        }
        let summary = text.components(separatedBy: "RAW TX HEX").first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? text
        return ReplayPreparation(token: token,
                                 frequencyMHz: capture("([0-9]+\\.[0-9]+) MHz").flatMap { Double($0) },
                                 pulseCount: capture("([0-9]+) pulses").flatMap { Int($0) },
                                 summary: summary)
    }

    func confirmSubGHzReplay(token: String) async throws -> String {
        Self.omniOutput(try await omni("subghz tx confirm \(token)"))
    }

    func cancelSubGHzReplay() async {
        _ = try? await omni("subghz tx cancel")
    }

    // MARK: - Handheld decoder for phone-scanned BLE (/api/decode/ble)

    func decodeBLE(advHex: String) async throws -> [String: Any] {
        try ARIAJSONResponse.object(try await getData("/api/decode/ble?adv=\(advHex)"), endpoint: "/api/decode/ble")
    }

    // MARK: - Omni command evidence (/api/omni)

    /// Runs a read-only omni command whose "output" is itself JSON (evidence pages) and
    /// returns that inner object. The handheld refuses these while in download mode.
    func omniJSON(_ command: String) async throws -> [String: Any] {
        var components = URLComponents(url: url("/api/omni"), resolvingAgainstBaseURL: true)
        components?.queryItems = [URLQueryItem(name: "cmd", value: command)]
        guard let target = components?.url else { throw Failure(message: "bad omni command", statusCode: nil) }
        let outer = try ARIAJSONResponse.object(try await getData(target.absoluteString), endpoint: "/api/omni \(command)")
        guard let text = outer["output"] as? String, let data = text.data(using: .utf8) else {
            throw Failure(message: "\(command): no output", statusCode: nil)
        }
        guard (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else {
            throw Failure(message: "\(command): \(String(text.prefix(140)))", statusCode: nil)   // e.g. download mode notice
        }
        return try ARIAJSONResponse.object(data, endpoint: command)
    }

    // MARK: - Persistent capture log (firmware aria_log.h)

    /// History pages and the event stream are long transfers over the AP; they get their own
    /// session so the 8 s / 15 s snapshot timeouts above never cut them off.
    private let longSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 45            // idle gap; the stream pings every 15 s
        config.timeoutIntervalForResource = 7 * 24 * 3600
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = ["User-Agent": "ARIA-iOS/1.0"]
        return URLSession(configuration: config)
    }()

    private func getLong(_ path: String) async throws -> Data {
        // The log answers 503 BUSY while its writer holds the flash lock; that is a retry, not a failure.
        var attempt = 0
        while true {
            let (data, resp) = try await longSession.data(from: url(path))
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(code) { return data }
            attempt += 1
            if code != 503 || attempt >= 6 {
                let body = String(decoding: data.prefix(160), as: UTF8.self)
                throw Failure(message: "HTTP \(code) for \(path) \(body)", statusCode: code)
            }
            try await Task.sleep(nanoseconds: UInt64(attempt) * 500_000_000)
        }
    }

    /// GET /api/log/stats — the handheld's own per-source totals.
    func logStats() async throws -> [String: Any] {
        try ARIAJSONResponse.object(try await getLong("/api/log/stats"), endpoint: "/api/log/stats")
    }

    /// GET /api/log — records with seq > sinceSeq, oldest first.
    func logPage(_ source: ARIALogSource, sinceSeq: Int, limit: Int) async throws -> [String: Any] {
        let path = "/api/log?source=\(source.rawValue)&since_seq=\(sinceSeq)&limit=\(limit)"
        return try ARIAJSONResponse.object(try await getLong(path), endpoint: path)
    }

    struct StreamEvent {
        var id: String?
        var event = "message"
        var data = ""
    }

    /// GET /api/stream (Server-Sent Events). Ends when the connection drops; the caller
    /// reconnects with the last id and re-pages /api/log from its cursors to cover any gap.
    func events(lastEventID: String?) -> AsyncThrowingStream<StreamEvent, Error> {
        let request: URLRequest = {
            var req = URLRequest(url: url("/api/stream"))
            req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            if let lastEventID { req.setValue(lastEventID, forHTTPHeaderField: "Last-Event-ID") }
            return req
        }()
        let session = longSession
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, resp) = try await session.bytes(for: request)
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    guard code == 200 else { throw Failure(message: "HTTP \(code) for /api/stream", statusCode: code) }
                    // Parsed by hand: AsyncBytes.lines skips the blank lines that end SSE events.
                    var line: [UInt8] = []
                    var event = StreamEvent()
                    for try await byte in bytes {
                        guard byte == 0x0A else { line.append(byte); continue }
                        if line.last == 0x0D { line.removeLast() }
                        if line.isEmpty {
                            if !event.data.isEmpty { continuation.yield(event) }
                            event = StreamEvent(id: event.id)
                        } else if line.first != 0x3A {   // ':' = comment
                            let text = String(decoding: line, as: UTF8.self)
                            let parts = text.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                            var value = parts.count > 1 ? String(parts[1]) : ""
                            if value.hasPrefix(" ") { value.removeFirst() }
                            switch parts[0] {
                            case "id": event.id = value
                            case "event": event.event = value
                            case "data": event.data += event.data.isEmpty ? value : "\n" + value
                            default: break
                            }
                        }
                        line.removeAll(keepingCapacity: true)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
