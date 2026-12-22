import Foundation

/// Appends each live device to `Documents/live_session.json` as it arrives, so the
/// operator keeps a complete on-phone log even if the ARIA Wi-Fi drops mid-session.
///
/// The file is NDJSON: one JSON object per line, written with an append handle so
/// nothing is held in memory and the log grows O(1) per device. `startNewSession()`
/// truncates it when a fresh stream begins; the Share button exports whatever is on disk.
final class LiveSessionLogger {
    static let fileName = "live_session.json"

    /// Documents/live_session.json — visible to the Files app export / Share sheet.
    static var fileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent(fileName)
    }

    private let url = LiveSessionLogger.fileURL
    private let queue = DispatchQueue(label: "com.rockstars4nny.aria.livelog")
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    /// Truncate and start a fresh session file. Safe to call before the stream opens.
    func startNewSession() {
        queue.async {
            FileManager.default.createFile(atPath: self.url.path, contents: Data())
        }
    }

    /// Append one device as a single NDJSON line. Opens, seeks to end, writes, closes —
    /// never buffers the whole log in memory.
    func append(_ device: ARIALiveDevice) {
        queue.async {
            guard var line = try? self.encoder.encode(device) else { return }
            line.append(0x0A) // '\n'
            if !FileManager.default.fileExists(atPath: self.url.path) {
                FileManager.default.createFile(atPath: self.url.path, contents: line)
                return
            }
            guard let handle = try? FileHandle(forWritingTo: self.url) else { return }
            defer { try? handle.close() }
            if #available(iOS 13.4, *) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: line)
            } else {
                handle.seekToEndOfFile()
                handle.write(line)
            }
        }
    }

    /// Number of devices currently logged (line count). For UI display.
    func loggedCount() -> Int {
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) else { return 0 }
        return text.split(separator: "\n").count
    }

    /// True if there is an exportable log on disk.
    var hasLog: Bool {
        (try? url.checkResourceIsReachable()) == true && loggedCount() > 0
    }
}
