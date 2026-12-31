// Checks for License.swift and Updates.swift
import Foundation
import CryptoKit
func expect(_ ok: Bool, _ what: String) { print(ok ? "PASS: \(what)" : "FAIL: \(what)"); if !ok { exit(1) } }
func why(_ work: () throws -> Void) -> String { do { try work(); return "" } catch { return error.localizedDescription } }
let owner = P256.Signing.PrivateKey(), pub = owner.publicKey.x963Representation.base64EncodedString()
func make(_ name: String, _ expires: String, title: String = "FIFA23 key v1", by key: P256.Signing.PrivateKey = owner) throws -> String {
    let body = "\(title)\nname: \(name)\nexpires: \(expires)"
    return body + "\nsig: " + (try key.signature(for: Data(body.utf8))).derRepresentation.base64EncodedString() + "\n"
}
func code(_ text: String) -> String { "FIFA23-" + Data(text.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }

let good = try make("โตโต้", "never"), key = try License(text: good, publicKey: pub)
expect(key.holder == "โตโต้" && !key.over(at: .distantFuture) && key.id.range(of: "^[0-9a-f]{32}$", options: .regularExpression) != nil, "a signed key is read")
expect(try License(pasted: "  " + code(good) + "\n", publicKey: pub) == key && License(pasted: good.replacingOccurrences(of: "\n", with: "\r\n"), publicKey: pub) == key, "the one-line code and the file are the same key")
expect(why { _ = try License(text: good.replacingOccurrences(of: "โตโต้", with: "ใครก็ได้"), publicKey: pub) }.contains("ลายเซ็น"), "a changed name is refused")
expect(why { _ = try License(text: make("x", "never", by: P256.Signing.PrivateKey()), publicKey: pub) }.contains("ลายเซ็น"), "another's signature is refused")
expect(why { _ = try License(text: make("x", "never", title: "PES2018 key v1"), publicKey: pub) }.contains("PES 2018"), "a PES 2018 key is told apart")
expect(why { _ = try License(pasted: "PES18-abc", publicKey: pub) }.contains("PES 2018") && why { _ = try License(pasted: "FIFA23-%%", publicKey: pub) }.contains("ไม่ครบ"), "wrong codes say what is wrong")
expect((try? License(text: make("x", "2027-02-30"), publicKey: pub)) == nil, "a day that does not exist is refused")
expect((try? P256.Signing.PublicKey(x963Representation: Data(base64Encoded: License.owner)!)) != nil, "the owner's public key is one")

let timed = try License(text: make("x", "2027-01-31"), publicKey: pub)
func day(_ d: Int, _ h: Int, _ m: Int = 1) -> Date { Calendar(identifier: .gregorian).date(from: DateComponents(year: 2027, month: m, day: d, hour: h))! }
expect(!timed.over(at: day(31, 23)) && timed.over(at: day(1, 0, 2)), "it works to the end of its last day")
expect(License.offline(timed, lastGood: day(1, 0), now: day(1, 1)) != nil && License.offline(key, lastGood: day(1, 0), now: day(7, 0)) == nil && License.offline(key, lastGood: day(1, 0), now: day(9, 0)) != nil
       && License.offline(key, lastGood: nil, now: day(1, 0)) != nil && License.offline(key, lastGood: day(20, 0), now: day(1, 0)) != nil, "without the internet")

let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
expect(why { _ = try License.find(in: folder, publicKey: pub) } == "ยังไม่มีคีย์", "no key yet")
try Data(good.utf8).write(to: folder.appendingPathComponent("JPCPhone.key.txt"))
expect(try License.find(in: folder, publicKey: pub) == key, "a file whose .txt is hidden is found")
try timed.save(in: folder)
expect(try License.find(in: folder, publicKey: pub) == timed && FileManager.default.contentsOfDirectory(atPath: folder.path) == ["JPCPhone.key"], "a new key takes the old one's place")

func say(_ s: String) -> License.Answer { License.answer(status: 200, Data(s.utf8)) }
expect(say(#"{"ok":true}"#) == .allowed && License.answer(status: 404, nil) == .allowed && say("<html>") == .none && License.answer(status: 0, nil) == .none, "the server's answers")
expect(say(#"{"ok":false,"reason":"devices","max":3}"#) == .refused("คีย์นี้ใช้ครบ 3 เครื่องแล้ว ติดต่อ JPCPhone"), "too many phones")
expect(License.date("Thu, 31 Dec 2026 15:08:36 GMT") == Date(timeIntervalSince1970: 1798729716), "the server's clock")

let list = UpdateList(Data(#"{"latest_build":34,"notes":"a","url":"https://x.y/z","ipa_url":"http://x.y/a.ipa"}"#.utf8))
expect(list?.build == 34 && list?.page?.host == "x.y" && list?.ipa == nil && UpdateList(Data("404".utf8)) == nil, "the list, and only https links from it")
if CommandLine.arguments.count > 1 { let own = UpdateList(try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))); expect(own?.page != nil, "store/updates.json reads") }
let zip = folder.appendingPathComponent("a.ipa"), bytes = Data([0x50, 0x4b, 3, 4, 9]); try bytes.write(to: zip)
let sum = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
expect(IPAFile.right(zip, sha256: "") && IPAFile.right(zip, sha256: sum) && !IPAFile.right(zip, sha256: String(repeating: "0", count: 64)), "an IPA and its sum")
try Data("<html>".utf8).write(to: zip); expect(!IPAFile.right(zip, sha256: ""), "a web page is no IPA")
