// What a bug report sends (Report.swift): the message, the pictures and the end of the log, in the form the owner's PES 2018 report service takes (pes2018-ios tools/stats-worker, POST /crash),
// so that both games' reports lie in one list. Foundation only: test.sh runs it on a Mac.
import Foundation

enum ReportBody {
    static let tail = 400 * 1024, head = 8 * 1024, note = 1900, pictures = 3   // the service keeps 512 KB of log and 2000 characters

    /// The end of a log, where what went wrong is, and its start, which holds the settings and the memory the app was given.
    static func trimmed(_ log: Data) -> String {
        guard log.count > head + tail else { return String(decoding: log, as: UTF8.self) }
        let newline = UInt8(ascii: "\n")
        var start = log.prefix(head), end = log.suffix(tail)
        if let i = start.lastIndex(of: newline) { start = start[...i] }
        if let i = end.firstIndex(of: newline) { end = end[end.index(after: i)...] }
        return String(decoding: start, as: UTF8.self) + "...\n" + String(decoding: end, as: UTF8.self)
    }

    /// The log a report is about. Before the game starts, this run's log holds only the launcher: the run before comes first, then the launcher's own words (a mod that was refused).
    static func log(in documents: URL, playing: Bool) -> String {
        let now = documents.appendingPathComponent("log.txt"), before = documents.appendingPathComponent("log.prev.txt")
        let size = ((try? FileManager.default.attributesOfItem(atPath: before.path))?[.size] as? Int) ?? 0
        let data = (try? Data(contentsOf: !playing && size > 16 * 1024 ? before : now, options: .mappedIfSafe)) ?? Data()
        guard !data.isEmpty else { return "(no log on this device)" }
        guard !playing, size > 16 * 1024, let own = try? Data(contentsOf: now), !own.isEmpty else { return trimmed(data) }
        return trimmed(data) + "\n=== this run, in the launcher ===\n" + String(decoding: own.suffix(16 * 1024), as: UTF8.self)
    }

    /// A random name for this device, made once: the service takes one report every two minutes from each.
    static func device(_ defaults: UserDefaults = .standard) -> String {
        if let id = defaults.string(forKey: "report.device"), id.count == 32 { return id }
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        defaults.set(id, forKey: "report.device"); return id
    }

    static func json(device: String, note: String, log: String, jpegs: [Data], build: String, model: String, ios: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["device": device, "kind": "manual", "note": "[FIFA 23] " + note.prefix(Self.note), "log": log,
                                                    "images": jpegs.prefix(pictures).map { $0.base64EncodedString() }, "build": build, "model": model, "ios": ios] as [String: Any])
    }

    enum Answer: Equatable { case sent(id: Int, pictures: Int), slow, failed }
    static func answer(_ data: Data?) -> Answer {
        guard let data, let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return .failed }
        if o["ok"] as? Bool == true, let id = o["id"] as? Int { return .sent(id: id, pictures: o["images"] as? Int ?? 0) }
        return o["reason"] as? String == "slow" ? .slow : .failed
    }
}
