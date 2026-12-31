// test.sh builds this with Mods.swift: mods made here by hand, read back from where the game would look
import Foundation

func expect(_ ok: Bool, _ what: String) { print(ok ? "ok: \(what)" : "FAIL: \(what)"); if !ok { exit(1) } }
func failure(_ body: () throws -> Void) -> String { do { try body(); return "" } catch { return error.localizedDescription } }
let fm = FileManager.default, here = fm.temporaryDirectory.appendingPathComponent("mods-" + UUID().uuidString)
let defaults = UserDefaults(suiteName: "mods-test")!; defaults.removePersistentDomain(forName: "mods-test")
let store = ModStore(root: here.appendingPathComponent("mods"), defaults: defaults)
func big(_ size: Int, _ fill: UInt8 = 0) -> Data {
    var d = Data("BIG4".utf8); for s in [0, 8, 16, 24] { d.append(UInt8(size >> s & 255)) }
    while d.count < size { d.append(fill == 0 ? UInt8(truncatingIfNeeded: d.count &* 31 >> 3) : fill) }
    return d
}
func write(_ path: String, _ d: Data) { let u = here.appendingPathComponent(path); try! fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try! d.write(to: u) }
func zip(_ folder: String, _ name: String, _ extra: [String] = []) -> URL {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); p.currentDirectoryURL = here.appendingPathComponent(folder)
    p.arguments = ["-qr"] + extra + ["../\(name)", "."]; try! p.run(); p.waitUntilExit(); return here.appendingPathComponent(name)
}
func mod(_ path: String) -> Data? { try? Data(contentsOf: store.root.appendingPathComponent(path)) }

expect(ModPath.game("files/data/loc/locale.big") == "data/loc/locale.big" && ModPath.game("locale.big") == "data/loc/locale.big", "locale.big, wrapped or alone")
expect(ModPath.game("Mod/romfs/DATA/UI/imgassets/heads/2dheads1.BIG") == "data/ui/imgAssets/heads/2dheads1.big" && ModPath.game("x/Data0.big") == "data0.big", "the game's own spelling")
expect(ModPath.game("Thai/locale.big.splice") == "data/loc/locale.big.splice" && ModPath.game("data1.bh.splice") == "data1.bh.splice", "changes to a game file")
expect(ModPath.game("a/readme.txt") == nil && ModPath.game("__MACOSX/._data0.big") == nil && ModPath.game("m/exefs/main") == nil && ModPath.game("../data/../x.big") == nil, "what is not a game file")

let locale = big(3_000_001)
write("thai/files/data/loc/locale.big", locale); write("thai/files/data0.big", big(900, 7)); write("thai/files/data0.bh", Data("ViV4....".utf8)); write("thai/อ่านก่อน.txt", Data("x".utf8))
expect(try! store.add([zip("thai", "ไทย.zip")]) == ["ไทย"], "a packed .zip is added")
expect(mod("ไทย/data/loc/locale.big") == locale && mod("ไทย/data0.big") == big(900, 7) && store.list()[0].files == 3, "its files are whole and in place")
expect(try! store.add([zip("thai", "stored.zip", ["-0"])]) == ["stored"] && mod("stored/data/loc/locale.big") == locale, "a .zip without packing")
write("wrap/inner.zip", try! Data(contentsOf: here.appendingPathComponent("stored.zip")))
expect(try! store.add([zip("wrap", "wrapped.zip")]) == ["wrapped"] && mod("wrapped/data/loc/locale.big") == locale, "a .zip in a .zip")
expect(try! store.add([here.appendingPathComponent("thai/files/data")]) == ["data"] && mod("data/data/loc/locale.big") == locale, "the data folder itself")
write("loose/locale.big", big(100, 1)); write("loose/patch.big", big(100, 2))
expect(try! store.add([here.appendingPathComponent("loose/locale.big"), here.appendingPathComponent("loose/patch.big")]) == ["locale"] && mod("locale/patch.big") != nil, "loose files make one mod")

expect(store.list().map(\.name) == ["locale", "data", "wrapped", "stored", "ไทย"], "the newest comes first")
store.first("ไทย"); for n in ["data", "wrapped", "stored"] { store.set(n, on: false) }
expect(store.overlay == ["ไทย", "locale"].map { store.root.appendingPathComponent($0).path }.joined(separator: ":"), "the host gets those that are on, in order")
write("thai/files/data/loc/locale.big", big(200, 9))
expect(try! store.add([zip("thai", "new/ไทย.zip".replacingOccurrences(of: "new/", with: ""), ["-FS"])]) == ["ไทย"] && mod("ไทย/data/loc/locale.big") == big(200, 9), "the same name replaces the old one")
try! store.remove("locale"); expect(!store.list().contains { $0.name == "locale" }, "a mod is deleted")

write("mods/dropped.zip", try! Data(contentsOf: here.appendingPathComponent("stored.zip"))); write("mods/a-bad.zip", Data("x".utf8))
expect(failure { _ = try store.takeDropped() }.contains("เสีย") && mod("dropped/data/loc/locale.big") == locale && store.dropped.map(\.lastPathComponent) == ["a-bad.zip"], "a .zip put into the folder is unpacked, a bad one stays")
try! fm.removeItem(at: store.root.appendingPathComponent("a-bad.zip")); try! store.remove("dropped")

write("cut/locale.big", big(5000).prefix(4000)); let before = store.list()
expect(failure { _ = try store.add([here.appendingPathComponent("cut/locale.big")]) }.contains("ไม่ครบ"), "a .big that was cut off")
write("pc/mod.fifamod", Data("x".utf8)); expect(failure { _ = try store.add([here.appendingPathComponent("pc")]) }.contains("PC"), "a mod for the PC")
var half = try! Data(contentsOf: here.appendingPathComponent("stored.zip")); half[half.count / 2] ^= 1; write("broken.zip", half)
expect(failure { _ = try store.add([here.appendingPathComponent("broken.zip")]) }.contains("เสีย"), "a damaged .zip")
write("short.zip", half.prefix(half.count / 2)); expect(failure { _ = try store.add([here.appendingPathComponent("short.zip")]) }.contains("เสีย"), "half a .zip")
write("two/a/locale.big", big(50)); write("two/b/locale.big", big(60)); expect(failure { _ = try store.add([here.appendingPathComponent("two")]) }.contains("มากกว่าหนึ่ง"), "two choices in one mod")
expect(store.list() == before && (try! fm.contentsOfDirectory(atPath: store.root.path)).allSatisfy { !$0.hasPrefix(".") }, "a mod that fails leaves nothing behind")
try? fm.removeItem(at: here); print("mods ok")
