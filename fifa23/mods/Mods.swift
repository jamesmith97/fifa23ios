// Mods: folders of changed game files in Documents/mods, which the host reads in place of the game's own (DM_ROMFS_OVERLAY, hle_fs.c). The game files themselves are never touched.
// A mod comes from a .zip, a folder or loose files. Whatever folders a mod author wrapped around them, each file is put where the game looks for it; anything else (notes, pictures) is left out.
import Compression
import Foundation

struct ModError: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}

struct Mod: Identifiable, Equatable {
    let name: String
    var on: Bool
    var files: Int
    var size: Int64
    var id: String { name }
}

/// Where a file of a mod belongs in the game (01001C8016B4E000 1.0.3), or nil when it is not a game file.
enum ModPath {
    private static let nested: [String: String] = {
        var out = ["locale.big": "data/loc/locale.big", "attribdb.bin": "data/attribdbgameplay/attribdb.bin", "attribdb.vlt": "data/attribdbgameplay/attribdb.vlt",
                   "ant.cbac": "data/ant.cbac", "common.cbac": "data/common.cbac"]
        for end in ["big", "bh"] {
            for i in 0..<4 { out["2dheads\(i).\(end)"] = "data/ui/imgAssets/heads/2dheads\(i).\(end)" }
            out["2dheads_patch.\(end)"] = "data/ui/imgAssets/heads_patch/2dheads_patch.\(end)"
            out["2dheads.\(end)"] = "data/ui/imgAssets/playerHeads/2dheads.\(end)"
        }
        return out
    }()

    static func game(_ path: String) -> String? {
        if path.lowercased().hasSuffix(".splice") { return game(String(path.dropLast(7))).map { $0 + ".splice" } }   // changes to a game file (splice.h)
        let parts = path.split(separator: "/").map(String.init), low = parts.map { $0.lowercased() }
        guard let base = low.last, !parts.contains(where: { $0.hasPrefix(".") || $0 == "__MACOSX" }), !low.contains("exefs") else { return nil }
        if let i = low.lastIndex(of: "data"), i < parts.count - 1 {   // the game tells upper from lower case: files it is known to have get its spelling
            let own = (["data"] + parts[(i + 1)...]).joined(separator: "/")
            return nested.values.first { $0.lowercased() == own.lowercased() } ?? own
        }
        if let known = nested[base] { return known }
        if base == "memoryfw.ini" || base.hasSuffix(".big") || base.hasSuffix(".bh") { return base }
        if base.hasSuffix(".vp6") { return "data/movies/" + parts[parts.count - 1] }
        if let i = low.lastIndex(of: "romfs"), i < parts.count - 1 { return parts[(i + 1)...].joined(separator: "/") }
        return nil
    }
}

/// A .zip read piece by piece, so that a large one does not have to fit in memory.
final class ZipReader {
    struct Entry { let name: String; let method, flags: Int; let crc: UInt32; let packed, size, offset: Int }
    private(set) var entries: [Entry] = []
    private let file: FileHandle
    private static let chunk = 1 << 20

    init(_ url: URL) throws {
        file = try FileHandle(forReadingFrom: url)
        let length = Int(try file.seekToEnd()), broken = ModError("ไฟล์ .zip เสียหรือโหลดมาไม่ครบ")
        let tail = try read(at: max(0, length - 65557), count: min(length, 65557))
        guard let end = stride(from: tail.count - 22, through: 0, by: -1).first(where: { Self.u32(tail, $0) == 0x06054b50 }) else { throw broken }
        let count = Self.u16(tail, end + 10), size = Int(Self.u32(tail, end + 12)), start = Int(Self.u32(tail, end + 16))
        guard count != 0xffff, start != 0xffff_ffff else { throw ModError("ไฟล์ .zip ใหญ่เกิน 4 GB") }
        guard start + size <= length else { throw broken }
        let list = try read(at: start, count: size)
        var p = 0
        for _ in 0..<count {
            guard p + 46 <= list.count, Self.u32(list, p) == 0x02014b50 else { throw broken }
            let n = Self.u16(list, p + 28), next = p + 46 + n + Self.u16(list, p + 30) + Self.u16(list, p + 32)
            guard next <= list.count else { throw broken }
            let raw = Data(list[(p + 46)..<(p + 46 + n)])
            let name = (String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1) ?? "").replacingOccurrences(of: "\\", with: "/")
            entries.append(Entry(name: name, method: Self.u16(list, p + 10), flags: Self.u16(list, p + 8), crc: Self.u32(list, p + 16),
                                 packed: Int(Self.u32(list, p + 20)), size: Int(Self.u32(list, p + 24)), offset: Int(Self.u32(list, p + 42))))
            p = next
        }
    }
    deinit { try? file.close() }

    func extract(_ e: Entry, to url: URL) throws {
        let broken = ModError("\((e.name as NSString).lastPathComponent) ใน .zip เสียหรือโหลดมาไม่ครบ")
        guard e.flags & 1 == 0 else { throw ModError("ไฟล์ .zip ตั้งรหัสไว้ ให้แตกไฟล์ก่อนแล้วเลือกโฟลเดอร์") }
        guard e.packed != 0xffff_ffff, e.size != 0xffff_ffff, e.offset != 0xffff_ffff else { throw ModError("ไฟล์ใน .zip ใหญ่เกิน 4 GB") }
        guard e.method == 0 || e.method == 8 else { throw ModError("ไฟล์ .zip บีบอัดแบบที่แอปไม่รู้จัก ให้แตกไฟล์ก่อนแล้วเลือกโฟลเดอร์") }
        let head = try read(at: e.offset, count: 30)
        guard Self.u32(head, 0) == 0x04034b50 else { throw broken }
        var at = e.offset + 30 + Self.u16(head, 26) + Self.u16(head, 28), left = e.packed
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw ModError("บันทึกไฟล์มอดไม่ได้ พื้นที่ในเครื่องอาจเต็ม") }
        let out = try FileHandle(forWritingTo: url)
        defer { try? out.close() }
        var crc: UInt32 = 0xffff_ffff, written = 0
        func put(_ d: Data) throws {
            written += d.count
            guard written <= e.size else { throw broken }
            var c = crc; let table = Self.table
            d.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in for b in bytes { c = table[Int((c ^ UInt32(b)) & 0xff)] ^ (c >> 8) } }
            crc = c
            try out.write(contentsOf: d)
        }
        var inflate: OutputFilter?
        if e.method == 8 { inflate = try OutputFilter(.decompress, using: .zlib, bufferCapacity: Self.chunk) { (d: Data?) in if let d { try put(d) } } }
        while left > 0 {
            try autoreleasepool {
                let d = try read(at: at, count: min(left, Self.chunk))
                if let inflate { do { try inflate.write(d) } catch is FilterError { throw broken } } else { try put(d) }
                at += d.count; left -= d.count
            }
        }
        if let inflate { do { try inflate.finalize() } catch is FilterError { throw broken } }
        guard written == e.size, crc ^ 0xffff_ffff == e.crc else { throw broken }
    }

    private func read(at: Int, count: Int) throws -> Data {
        try file.seek(toOffset: UInt64(at))
        guard count > 0 else { return Data() }
        guard let d = try file.read(upToCount: count), d.count == count else { throw ModError("ไฟล์ .zip เสียหรือโหลดมาไม่ครบ") }
        return d
    }
    private static func u16(_ d: Data, _ i: Int) -> Int { let s = d.startIndex + i; return Int(d[s]) | Int(d[s + 1]) << 8 }
    private static func u32(_ d: Data, _ i: Int) -> UInt32 { UInt32(u16(d, i)) | UInt32(u16(d, i + 2)) << 16 }
    private static let table: [UInt32] = (0..<256).map { n in (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xedb8_8320 ^ (c >> 1) : c >> 1 } }
}

/// The mods in one folder. The first one in the list wins where two change the same file.
final class ModStore {
    let root: URL
    private let defaults: UserDefaults
    private let fm = FileManager.default

    init(root: URL, defaults: UserDefaults = .standard) { self.root = root; self.defaults = defaults }

    func list() -> [Mod] {
        let names = ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }.map(\.lastPathComponent)
        let order = defaults.stringArray(forKey: "mods.order") ?? [], off = Set(defaults.stringArray(forKey: "mods.off") ?? [])
        let sorted = order.filter(names.contains) + names.filter { !order.contains($0) }.sorted()
        return sorted.map { name in
            let files = self.files(root.appendingPathComponent(name))
            return Mod(name: name, on: !off.contains(name), files: files.count, size: files.reduce(0) { $0 + Int64($1.size) })
        }
    }

    func set(_ name: String, on: Bool) {
        var off = Set(defaults.stringArray(forKey: "mods.off") ?? [])
        if on { off.remove(name) } else { off.insert(name) }
        defaults.set(off.sorted(), forKey: "mods.off")
    }
    func first(_ name: String) { defaults.set([name] + list().map(\.name).filter { $0 != name }, forKey: "mods.order") }
    func remove(_ name: String) throws { try fm.removeItem(at: root.appendingPathComponent(name)); set(name, on: true) }

    /// What the host reads the mods from; nil without any.
    var overlay: String? {
        let on = list().filter { $0.on && $0.files > 0 }.map { root.appendingPathComponent($0.name).path }
        return on.isEmpty ? nil : on.joined(separator: ":")
    }

    /// Adds what was picked and returns the names of the new mods: a .zip or a folder is a mod of its own, loose files make one together. A mod of the same name is replaced.
    func add(_ picked: [URL]) throws -> [String] {
        var names: [String] = [], loose: [URL] = []
        for url in picked {
            var directory: ObjCBool = false
            let open = url.startAccessingSecurityScopedResource(); defer { if open { url.stopAccessingSecurityScopedResource() } }
            _ = fm.fileExists(atPath: url.path, isDirectory: &directory)
            switch url.pathExtension.lowercased() {
            case _ where directory.boolValue:
                names.append(try build(url.lastPathComponent) { place in
                    for f in self.files(url) { try place(url.lastPathComponent + "/" + f.path) { try self.fm.copyItem(at: url.appendingPathComponent(f.path), to: $0) } }
                })
            case "zip": names.append(try build(url.deletingPathExtension().lastPathComponent) { try self.unzip(url, $0) })
            case "rar", "7z": throw ModError("ใช้ได้เฉพาะ .zip ให้แตกไฟล์ .\(url.pathExtension) ก่อนแล้วเลือกโฟลเดอร์")
            default: loose.append(url)
            }
        }
        if let one = loose.first {
            names.append(try build(one.deletingPathExtension().lastPathComponent) { place in
                for url in loose {
                    let open = url.startAccessingSecurityScopedResource(); defer { if open { url.stopAccessingSecurityScopedResource() } }
                    try place(url.lastPathComponent) { try self.fm.copyItem(at: url, to: $0) }
                }
            })
        }
        return names
    }

    /// Mods still packed in the folder itself, put there with the Files app.
    var dropped: [URL] {
        ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []).filter { $0.pathExtension.lowercased() == "zip" }
    }
    /// Unpacks them; each goes once its mod is there. The others still get their turn when one cannot be used.
    func takeDropped() throws -> [String] {
        var names: [String] = [], problem: Error?
        for url in dropped { do { names += try add([url]); try fm.removeItem(at: url) } catch let e { problem = e } }
        if let problem { throw problem }
        return names
    }

    private typealias Place = (_ path: String, _ write: (URL) throws -> Void) throws -> Void

    private func unzip(_ url: URL, _ place: Place, inner: Bool = false) throws {
        let zip = try ZipReader(url), files = zip.entries.filter { !$0.name.hasSuffix("/") }
        // GitHub wraps a .zip in another
        if !inner, !files.contains(where: { ModPath.game($0.name) != nil }), let only = files.first(where: { $0.name.lowercased().hasSuffix(".zip") && !$0.name.hasPrefix("__MACOSX") }) {
            let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip"); defer { try? fm.removeItem(at: temp) }
            try zip.extract(only, to: temp)
            return try unzip(temp, place, inner: true)
        }
        for e in files { try place(e.name) { try zip.extract(e, to: $0) } }
    }

    /// Fills a hidden folder first, so that a mod that fails halfway never shows up or replaces a good one.
    private func build(_ title: String, _ fill: (Place) throws -> Void) throws -> String {
        var name = title.replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: CharacterSet(charactersIn: ". \n"))
        if name.isEmpty { name = "mod" }
        let new = root.appendingPathComponent(".new-" + UUID().uuidString)
        try fm.createDirectory(at: new, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: new) }
        var base = root, keep = URLResourceValues(); keep.isExcludedFromBackup = true; try? base.setResourceValues(keep)
        var count = 0
        try fill { path, write in
            guard let game = ModPath.game(path) else { return }
            let to = new.appendingPathComponent(game)
            guard !fm.fileExists(atPath: to.path) else { throw ModError("มี \(to.lastPathComponent) มากกว่าหนึ่งไฟล์ในมอดนี้ ให้เหลือแบบที่จะใช้แบบเดียว") }
            try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try write(to)
            try Self.check(to)
            count += 1
        }
        guard count > 0 else { throw ModError("ไม่พบไฟล์ของ FIFA 23 ใน \(title) มอดของ PC ใช้กับเกมนี้ไม่ได้") }
        let place = root.appendingPathComponent(name)
        if fm.fileExists(atPath: place.path) { try fm.removeItem(at: place) }
        try fm.moveItem(at: new, to: place)
        set(name, on: true); first(name)
        return name
    }

    /// EA's packages start with their kind, and a .big with its length: one that was cut off is refused here and not found out by the game.
    private static func check(_ url: URL) throws {
        let kind = url.pathExtension.lowercased()
        guard kind == "big" || kind == "bh" else { return }
        let file = try FileHandle(forReadingFrom: url); defer { try? file.close() }
        let head = [UInt8](try file.read(upToCount: 8) ?? Data()), name = url.lastPathComponent
        guard head.count == 8, head.starts(with: Array((kind == "big" ? "BIG" : "ViV").utf8)) else { throw ModError("\(name) ไม่ใช่ไฟล์ของเกม หรือไฟล์เสีย") }
        if head.starts(with: Array("BIG4".utf8)) {
            let length = UInt64(head[4]) | UInt64(head[5]) << 8 | UInt64(head[6]) << 16 | UInt64(head[7]) << 24
            guard try file.seekToEnd() >= length else { throw ModError("\(name) ไม่ครบ ให้โหลดหรือสร้างไฟล์ใหม่") }
        }
    }

    private func files(_ folder: URL) -> [(path: String, size: Int)] {
        guard let all = fm.enumerator(atPath: folder.path) else { return [] }
        var out: [(path: String, size: Int)] = []
        while let path = all.nextObject() as? String {
            if all.fileAttributes?[.type] as? FileAttributeType == .typeRegular, !(path as NSString).lastPathComponent.hasPrefix(".") {
                out.append((path, (all.fileAttributes?[.size] as? NSNumber)?.intValue ?? 0))
            }
        }
        return out
    }
}
