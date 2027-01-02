// The key a player needs before the game starts, as in the owner's PES 2018 app (pes2018-ios runtime/ios/license.h): a small text signed with the owner's private key. Only the public key is here;
// it is the same as PES 2018's, so the owner signs with the same signing-private.pem (tools/keys in pes2018-ios, or fifa23/access/keymaker.html). The four lines:
//     FIFA23 key v1
//     name: <holder>
//     expires: <YYYY-MM-DD or never>
//     sig: <base64 ECDSA P-256 / SHA-256 signature of the first three lines>
// A key sent as one line is "FIFA23-" and the file in base64url. It is kept as Documents/JPCPhone.key. Since a key can be copied, the owner's server (tools/stats-worker, POST /key) is asked each time
// whether it is still allowed. Foundation, CryptoKit and Security only: test.sh runs it on a Mac.
import Foundation
import CryptoKit
import Security

struct License: Equatable {
    static let titles = ["FIFA23 key v1"]          // add "PES2018 key v1" to let PES 2018 keys in
    static let prefixes = ["FIFA23-"]              // and "PES18-"
    static let owner = "BHjR2wC/oF3cg8jUQoolppTol0LPgkDM5xHio1cns6o9ArGeg1yCNsi0PmixZVW+1AQgwGG/QGMhxr02+i6k9eU="
    static let server = URL(string: "https://pes18-stats.nanthawatcharoenpon-nc.workers.dev/key")!
    static let fileName = "JPCPhone.key"
    static let offlineDays = 7.0

    let holder, expires, id: String   // id: the first 32 hex digits of SHA-256 over the signature's text, the same for every copy of the key
    let text: String

    struct Problem: LocalizedError, Equatable { let errorDescription: String?; init(_ s: String) { errorDescription = s } }

    /// Reads a key and checks its signature; the date is looked at apart from that (over(at:)).
    init(text: String, publicKey: String = License.owner) throws {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.count >= 4, lines[1].hasPrefix("name: "), lines[2].hasPrefix("expires: "), lines[3].hasPrefix("sig: ") else { throw Problem("ไฟล์คีย์ไม่ถูกรูปแบบ") }
        guard Self.titles.contains(lines[0]) else { throw Problem(lines[0].hasPrefix("PES2018") ? "คีย์นี้เป็นของ PES 2018 ต้องใช้คีย์ของ FIFA 23" : "ไฟล์คีย์ไม่ถูกรูปแบบ") }
        let signature = String(lines[3].dropFirst(5)), body = lines[0...2].joined(separator: "\n")
        guard let point = Data(base64Encoded: publicKey), let key = try? P256.Signing.PublicKey(x963Representation: point),
              let der = Data(base64Encoded: signature), let sig = try? P256.Signing.ECDSASignature(derRepresentation: der),
              key.isValidSignature(sig, for: Data(body.utf8)) else { throw Problem("คีย์ไม่ถูกต้อง (ลายเซ็นไม่ผ่าน)") }
        holder = String(lines[1].dropFirst(6)); expires = String(lines[2].dropFirst(9))
        id = SHA256.hash(data: Data(signature.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        self.text = lines[0...3].joined(separator: "\n") + "\n"
        if expires != "never", end == nil { throw Problem("ไฟล์คีย์ไม่ถูกรูปแบบ") }
    }

    /// A key as the owner sends it: the one-line code, or the file's own text.
    init(pasted: String, publicKey: String = License.owner) throws {
        let s = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.contains("sig: ") { try self.init(text: s, publicKey: publicKey); return }
        guard let prefix = Self.prefixes.first(where: s.hasPrefix) else {
            throw Problem(s.hasPrefix("PES18-") ? "โค้ดนี้เป็นของ PES 2018 ต้องใช้โค้ดที่ขึ้นต้นด้วย FIFA23-" : "โค้ดคีย์ต้องขึ้นต้นด้วย FIFA23-")
        }
        var b = String(s.dropFirst(prefix.count).filter { !$0.isWhitespace }).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        guard let data = Data(base64Encoded: b), let text = String(data: data, encoding: .utf8) else { throw Problem("โค้ดคีย์ไม่ครบหรือพิมพ์ผิด") }
        try self.init(text: text, publicKey: publicKey)
    }

    /// The end of the last day, by this phone's time zone.
    private var end: Date? {
        let p = expires.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, expires.count == 10 else { return nil }
        let calendar = Calendar(identifier: .gregorian), day = DateComponents(year: p[0], month: p[1], day: p[2])
        guard day.isValidDate(in: calendar), let start = calendar.date(from: day) else { return nil }
        return calendar.date(byAdding: .day, value: 1, to: start)
    }
    func over(at now: Date) -> Bool { end.map { now >= $0 } ?? false }
    var overText: String { "คีย์หมดอายุแล้ว (\(expires))" }

    // MARK: on the phone

    static func places(_ documents: URL) -> [URL] { ["", "Inbox/"].flatMap { d in [fileName, fileName + ".txt"].map { documents.appendingPathComponent(d + $0) } } }   // the Files app hides a .txt
    /// The key on the phone. Throws what is wrong with the one there is, or that there is none.
    static func find(in documents: URL, publicKey: String = License.owner) throws -> License {
        var wrong: Error?
        for url in places(documents) {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            do { return try License(text: text, publicKey: publicKey) } catch { wrong = wrong ?? error }
        }
        throw wrong ?? Problem("ยังไม่มีคีย์")
    }
    func save(in documents: URL) throws { Self.remove(in: documents); try Data(text.utf8).write(to: documents.appendingPathComponent(Self.fileName), options: .atomic) }
    static func remove(in documents: URL) { for url in places(documents) { try? FileManager.default.removeItem(at: url) } }

    // MARK: the owner's server

    enum Answer: Equatable { case allowed, refused(String), none }
    static func answer(status: Int, _ data: Data?) -> Answer {
        if status == 404 { return .allowed }   // a server without the check: the signature is enough, as in PES 2018
        guard let data, let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let ok = o["ok"] as? Bool else { return .none }
        if ok { return .allowed }
        switch o["reason"] as? String {
        case "revoked": return .refused("คีย์นี้ถูกยกเลิกแล้ว ติดต่อ JPCPhone เพื่อขอคีย์ใหม่")
        case "devices": return .refused("คีย์นี้ใช้ครบ \(o["max"] as? Int ?? 2) เครื่องแล้ว ติดต่อ JPCPhone")
        default: return .refused("เซิร์ฟเวอร์ไม่อนุญาตให้ใช้คีย์นี้")
        }
    }
    static func date(_ header: String?) -> Date? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "GMT"); f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return header.flatMap(f.date(from:))
    }
    /// What to do without an answer: a key that never ends plays for a week after the last good answer. One with an end needs the server's clock each time, or the phone's could be set back.
    static func offline(_ key: License, lastGood: Date?, now: Date) -> String? {
        if key.expires != "never" { return "ต่ออินเทอร์เน็ตก่อนเล่น คีย์ที่มีวันหมดอายุต้องตรวจทุกครั้งที่เปิดเกม" }
        if let lastGood, abs(now.timeIntervalSince(lastGood)) < offlineDays * 86400 { return nil }
        return "ต่ออินเทอร์เน็ตก่อนเล่น ต้องตรวจคีย์กับเซิร์ฟเวอร์อย่างน้อยทุก 7 วัน"
    }

    /// nil: play. Otherwise why not.
    func check(_ defaults: UserDefaults = .standard) async -> String? {
        let mark = "license.ok." + id
        var request = URLRequest(url: Self.server, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = "POST"; request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["key": id, "device": Self.device(defaults), "name": "[FIFA 23] " + holder])   // the name tells the owner's list which game it is
        let reply = try? await URLSession.shared.data(for: request), http = reply?.1 as? HTTPURLResponse
        switch Self.answer(status: http?.statusCode ?? 0, reply?.0) {
        case .refused(let why): defaults.removeObject(forKey: mark); return why
        case .none: return Self.offline(self, lastGood: defaults.object(forKey: mark) as? Date, now: Date())
        case .allowed:
            if over(at: Self.date(http?.value(forHTTPHeaderField: "Date")) ?? Date()) { return overText }
            defaults.set(Date(), forKey: mark); return nil
        }
    }

    /// A random name for this phone, kept in the Keychain so that installing the app again does not make it another one. An app signed without Keychain rights keeps it in its settings.
    static func device(_ defaults: UserDefaults = .standard) -> String {
        let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "fifa23.key.device", kSecAttrAccount: "device"]
        var found: CFTypeRef?
        if SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess, let data = found as? Data, let id = String(data: data, encoding: .utf8), id.count == 32 { return id }
        let kept = defaults.string(forKey: "license.device")
        let id = kept?.count == 32 ? kept! : UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        defaults.set(id, forKey: "license.device")
        SecItemDelete(item as CFDictionary)
        SecItemAdd(item.merging([kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, kSecValueData: Data(id.utf8)]) { $1 } as CFDictionary, nil)
        return id
    }
}
