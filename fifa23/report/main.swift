// Checks for ReportBody.swift
import Foundation
func expect(_ ok: Bool, _ what: String) { print(ok ? "PASS: \(what)" : "FAIL: \(what)"); if !ok { exit(1) } }
let long = Data((0..<40000).map { "บรรทัด \($0) of the log\n" }.joined().utf8), cut = ReportBody.trimmed(long)
expect(cut.hasPrefix("บรรทัด 0 ") && cut.hasSuffix("39999 of the log\n") && cut.contains("\n...\nบรรทัด ") && !cut.contains("\u{FFFD}") && cut.utf8.count < 420 * 1024, "a long log keeps its start and its end, cut at lines")
expect(ReportBody.trimmed(Data("short".utf8)) == "short", "a short log is whole")
let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
expect(ReportBody.log(in: folder, playing: false).hasPrefix("(no log"), "no log is said, since the service refuses an empty one")
try Data("now".utf8).write(to: folder.appendingPathComponent("log.txt")); try long.write(to: folder.appendingPathComponent("log.prev.txt"))
expect(ReportBody.log(in: folder, playing: true) == "now" && ReportBody.log(in: folder, playing: false) == cut + "\n=== this run, in the launcher ===\nnow", "in the game this run's log, before it the last run's and the launcher's")
let store = UserDefaults(suiteName: "report-test-\(UUID().uuidString)")!, id = ReportBody.device(store)
expect(id.range(of: "^[0-9a-f]{32}$", options: .regularExpression) != nil && ReportBody.device(store) == id, "the device's name is what the service takes, and stays")
let o = try JSONSerialization.jsonObject(with: ReportBody.json(device: id, note: "ค้าง", log: "x", jpegs: Array(repeating: Data([0xff, 0xd8, 1, 2]), count: 5), build: "FIFA23-24", model: "m", ios: "26")) as! [String: Any]
expect(o["note"] as? String == "[FIFA 23] ค้าง" && (o["images"] as? [String]) == Array(repeating: "/9gBAg==", count: 3) && o["kind"] as? String == "manual", "the report's fields")
expect(ReportBody.answer(Data(#"{"ok":true,"id":12,"images":2}"#.utf8)) == .sent(id: 12, pictures: 2) && ReportBody.answer(Data(#"{"ok":false,"reason":"slow"}"#.utf8)) == .slow && ReportBody.answer(Data("<html>".utf8)) == .failed && ReportBody.answer(nil) == .failed, "the service's answers")
