// Changed from Touchline 23 (MIT, github.com/ohxiaoguang/touchline23): the owner's Thai launcher in place of the settings form.
// The scan, the settings and the hand-over to the host are Touchline 23's.
//
// Launcher: the settings screen shown before the game starts (front_ios.m dm_show_launcher). Its settings come from the app's dm/launcher.json, which build_ipa.sh writes for this game
// from dm/games/settings.tsv (dm/games/settings.py): each sets an environment variable the host reads when the game starts. A variable an env file set (Documents/env.txt, the bundle's
// dm/env.txt; main.m lists them in DM_ENV_FILE_KEYS) is shown but kept. The choices are kept in UserDefaults. DM_LAUNCHER=0 in Documents/env.txt starts the game at once, as an app
// without launcher.json does.
//
// Game files: the App's own Documents is the scan root, searched at every depth by the shared module (dm/apple/ResourceDiscovery.swift, the same code the Mac launcher runs). The
// player picks the files where they are (PickedFiles, no copy) or drops them in through the Files app, and the launcher shows what was identified and checks it against this App's prepared modules before Play.
import SwiftUI
import Combine
import UIKit
import os
import Photos
import UniformTypeIdentifiers

private let defaults = UserDefaults.standard

/// The title this App was packed for: main.m sets it from the game profile (DM_GAME_ID) during
/// boot; Info.plist's NXTitleID is the fallback, as on the Mac.
private var titleID: UInt64 {
    if let text = ProcessInfo.processInfo.environment["DM_TITLE_ID"], let value = UInt64(text, radix: 16) { return value }
    return UInt64(Bundle.main.object(forInfoDictionaryKey: "NXTitleID") as? String ?? "", radix: 16) ?? 0
}

private var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

/// Scan, verify and hand the result to the host. Everything expensive runs off the main thread.
private final class ResourceScan: ObservableObject {
    @Published var busy = false
    @Published var message = "Looking for this game's files…"
    @Published var report: DiscoveryReport?
    @Published var chosen: ResourceCombination?
    @Published var checked = false
    private var revision = 0
    private var modules: [ModuleBuild] { ResourceDiscovery.preparedBuilds(bundle: .main) }
    var ready: Bool { checked && chosen != nil }
    var external: Bool { ProcessInfo.processInfo.environment["DM_RESOURCE_BACKEND"] == "nsp" }

    /// `note` replaces the report's own message (used after Play finds a changed file).
    func rescan(note: String? = nil) {
        revision += 1; let token = revision
        busy = true; checked = false; chosen = nil; report = nil; message = note ?? "Looking for this game's files…"
        let root = documents, title = titleID, modules = self.modules
        DispatchQueue.global(qos: .userInitiated).async {
            let report = ResourceDiscovery.scan(root: root, titleID: title, modules: modules)
            DispatchQueue.main.async {
                guard token == self.revision else { return }
                self.busy = false
                self.report = report
                self.message = note ?? report.message
                guard report.ready else { self.chosen = nil; return }
                report.applyEnvironment()
                report.excludeResourcesFromBackup()
                self.chosen = report.selection
                self.checked = true
            }
        }
    }

    @Published var refused = ""   // names of picked files that are not game files

    func pick(_ urls: [URL]) {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let bad = PickedFiles.add(urls)
            DispatchQueue.main.async { self.refused = bad.joined(separator: ", "); self.rescan() }
        }
    }

    func forget() { PickedFiles.clear(); refused = ""; rescan() }

    /// A conflict, or an update this App cannot use: the player decides here.
    func choose(_ combination: ResourceCombination) {
        chosen = combination
        checked = true
        report = report?.selecting(combination)
        _ = report?.applyEnvironment()
        message = "Using " + combination.summary + "."
        fputs("launcher: using \(combination.summary)\n", stderr)
    }

    /// Read the selection once more before the game mounts: a file that changed or a
    /// drive that went away is reported here, not inside the game.
    func verify(_ play: @escaping () -> Void) {
        guard let chosen, let report else { return }
        busy = true; message = "Checking the selected files…"
        let modules = self.modules, title = report.titleID
        DispatchQueue.global(qos: .userInitiated).async {
            let problem = ResourceDiscovery.verify(base: chosen.base, update: chosen.update,
                                                   keys: chosen.keys, titleID: title, modules: modules)
                ?? ResourceDiscovery.verifyAddons(chosen, titleID: title)
            DispatchQueue.main.async {
                self.busy = false
                if let problem { self.checked = false; self.message = problem; return }
                self.report?.selecting(chosen).applyEnvironment()
                self.checked = true
                play()
            }
        }
    }

    /// The path as the player sees it in the Files app (Documents is "On My iPhone → <App>").
    func shown(_ file: ResourceFile?) -> String {
        guard let file else { return "Not found" }
        let relative = file.path.hasPrefix(documents.path) ? String(file.path.dropFirst(documents.path.count)) : file.url.lastPathComponent
        return file.detail + " · " + (relative.hasPrefix("/") ? String(relative.dropFirst()) : relative)
    }
}

/// Thai as one of the game's languages: a translated language file in the app (fifa23/thai), which not every build has.
private enum Thai {
    static let code = "th-TH"
    static let folder: String? = {
        guard let path = Bundle.main.resourceURL?.appendingPathComponent("dm/thai").path, FileManager.default.fileExists(atPath: path + "/data/loc/locale.big.splice") else { return nil }
        return path
    }()
    static func offer(_ s: Setting) -> Setting {
        guard s.env == "DM_LANG", folder != nil, let options = s.options else { return s }
        return Setting(env: s.env, kind: s.kind, label: s.label, note: s.note, def: s.def, options: [[code, "ไทย"]] + options, min: s.min, max: s.max, step: s.step,
                       section: s.section, level: s.level, needs: s.needs, on: s.on, off: s.off)
    }
}

/// The mods in Documents/mods (Mods.swift): what the page shows and changes.
private final class ModList: ObservableObject {
    static let store = ModStore(root: documents.appendingPathComponent("mods"))
    @Published var mods = ModList.store.list()
    @Published var busy = false
    @Published var problem = ""

    func change(_ work: @escaping () throws -> Void) {
        busy = true; problem = ""
        DispatchQueue.global(qos: .userInitiated).async {
            var text = ""
            do { try work() } catch { text = error.localizedDescription; fputs("[RED] launcher: mods: \(text)\n", stderr) }
            let mods = Self.store.list()
            DispatchQueue.main.async { self.mods = mods; self.problem = text; self.busy = false }
        }
    }

    /// copies: the files are the picker's own copies in this app's temporary folder, and go once they are used.
    func add(_ urls: [URL], copies: Bool) {
        change {
            defer { if copies { urls.forEach { try? FileManager.default.removeItem(at: $0) } } }
            fputs("launcher: mods: picked \(urls.map(\.lastPathComponent))\n", stderr)
            fputs("launcher: mods: added \(try Self.store.add(urls))\n", stderr)
        }
    }

    /// Those put into Documents/mods as a .zip, with the Files app.
    func takeDropped() {
        guard !Self.store.dropped.isEmpty else { try? FileManager.default.createDirectory(at: Self.store.root, withIntermediateDirectories: true); return }
        change { fputs("launcher: mods: added \(try Self.store.takeDropped()) from the folder\n", stderr) }
    }

    /// Before the game starts: the mods that are on, unless an env file names its own. The Thai the app came with stands in for the game's English, below every mod.
    static func apply() {
        let kept = (ProcessInfo.processInfo.environment["DM_ENV_FILE_KEYS"] ?? "").split(separator: " ")
        var thai: String?
        if let folder = Thai.folder, ProcessInfo.processInfo.environment["DM_LANG"] == Thai.code { setenv("DM_LANG", "en-US", 1); thai = folder }
        guard !kept.contains("DM_ROMFS_OVERLAY") else { return }
        let roots = [store.overlay, thai].compactMap { $0 }.joined(separator: ":")
        if !roots.isEmpty { setenv("DM_ROMFS_OVERLAY", roots, 1); fputs("launcher: mods \(roots)\n", stderr) } else { unsetenv("DM_ROMFS_OVERLAY") }
    }
}

private func info(_ key: String) -> Any? { Bundle.main.object(forInfoDictionaryKey: key) }

/// The embedded-mode answer, computed once (a file-scope `let` initializes lazily) and logged so a player's log.txt
/// says which of the host's roots was used or what was missing. See BundledResources for why the roots are the host's.
private let bundledProblem: String? = {
    let problem = BundledResources.problem(environment: ProcessInfo.processInfo.environment,
                                           documents: documents.path,
                                           bundle: Bundle.main.resourcePath ?? "")
    fputs("launcher: embedded resources: \(problem ?? "ok")\n", stderr)
    return problem
}()

// MARK: - Look

private enum Look {
    static let text = Color(red: 0.97, green: 0.973, blue: 1)
    static let soft = Color(red: 0.867, green: 0.886, blue: 1)
    static let dim = Color(red: 0.725, green: 0.757, blue: 1)
    static let navy = Color(red: 0.043, green: 0.039, blue: 0.29)
    static let mint = Color(red: 0.239, green: 0.969, blue: 0.706)
    static let toggle = Color(red: 0.07, green: 0.79, blue: 0.54)
    static let pink = Color(red: 1, green: 0.76, blue: 0.925)
    static let glass = Color(red: 0.047, green: 0.043, blue: 0.275).opacity(0.80)
    static let row = Color.white.opacity(0.08)
    static let restart = Color(red: 1, green: 0.66, blue: 0.25)
    static let line = Color.white.opacity(0.13)
}

private let contactPage = URL(string: "https://www.facebook.com/share/1QceqqpiMt/")!
private let supportQR = URL(string: "https://github.com/jamesmith97/pes2018-ios/releases/download/Patch-thai/donate-qr.jpg")!

/// Thai words on the touch buttons (DmGamepad.m reads DM_PAD_LABELS).
private let padLabels = Setting(env: "DM_PAD_LABELS", kind: "toggle", label: "Thai button names", note: "", def: "1",
                                options: nil, min: nil, max: nil, step: nil, section: "Controls")

/// The chat button over the running game (fifa23/chat).
private let chatButton = Setting(env: "DM_CHAT", kind: "toggle", label: "Chat button in game", note: "", def: "1",
                                 options: nil, min: nil, max: nil, step: nil, section: "Game")

@_silgen_name("dm_chat_start") private func chatStart()
@_silgen_name("dm_chat_show") private func chatShow(_ playing: Int32)
@_silgen_name("dm_chat_bubble") private func chatBubble() -> UnsafeMutableRawPointer
@_silgen_name("dm_chat_place") private func chatPlace()

private let settingNames: [String: String] = [
    "DM_CHAT": "ปุ่มแชทขณะเล่น",
    "DM_FPS_TARGET": "อัตราเฟรม", "DM_RENDER_SCALE": "ความละเอียดภาพ", "DM_OPMODE": "โหมดเครื่อง",
    "DM_PRESENT_UPSCALE": "เพิ่มความคมภาพ", "DM_LANG": "ภาษาในเกม", "DM_PICTURE_FIT": "ขนาดภาพ",
    "DM_HUD": "แสดง HUD ขณะเล่น", "DM_TOUCH_HAPTICS": "สั่นเมื่อแตะปุ่ม", "DM_RUMBLE": "สั่นตามเกม",
    "DM_RUMBLE_GAIN": "ความแรงการสั่น", "DM_FPS_HOLD": "คุมจังหวะภาพเมื่อเฟรมมาช้า",
    "DM_METAL_HUD": "แสดงข้อมูลละเอียดของ Apple", "DM_TOUCH_INPUT": "ให้เกมรับการแตะหน้าจอ",
    "DM_TOUCH_CONTROLS": "แสดงปุ่มบนจอ", "DM_RIGHT_STICK_VISIBLE": "แสดงสติ๊กขวาในโหมด 3D",
    "DM_PAD_LABELS": "คำแปลไทยบนปุ่ม",
    "DM_PIC_LOOK": "โทนภาพ", "DM_PIC_BRIGHT": "ความสว่าง", "DM_PIC_CONTRAST": "คอนทราสต์", "DM_PIC_COLOUR": "ความสดของสี",
    "DM_PIC_WARM": "โทนเย็น/อุ่น", "DM_PIC_SHARP": "ความคม", "DM_PIC_AA": "ลบรอยหยักตามขอบ", "DM_PIC_GLOW": "แสงฟุ้งขณะแข่ง", "DM_ANISO": "ความชัดพื้นสนามไกล ๆ", "DM_GEAR": "ปุ่มฟันเฟืองขณะเล่น",
    "DM_TV": "เมื่อต่อทีวี",
    "DM_HEAT": "ลดภาระเองเมื่อร้อนจนกระตุก", "DM_CROWD": "จำนวนคนดูในสนาม", "DM_SHADOW": "เงา",
]
private let optionNames: [String: String] = [
    "Mirror": "สะท้อนจอ", "Smooth": "ลื่น", "Low lag": "หน่วงต่ำ",
    "Game default": "ตามเกม", "30 fps": "30", "60 fps": "60", "Docked": "ต่อทีวี", "Handheld": "พกพา",
    "Standard": "ปกติ", "Fit": "พอดีจอ", "Full screen": "เต็มจอ",
    "Natural": "ธรรมชาติ", "Vivid": "สดใส", "Extra vivid": "สดจัด", "Broadcast": "ถ่ายทอดสด", "Cinema": "ภาพยนตร์", "Soft": "อ่อน", "Strong": "ชัด", "Custom": "กำหนดเอง",
    "Off": "ปิด", "Few": "น้อย", "Half": "ครึ่งนึง", "On the ground": "เฉพาะบนพื้น", "Full": "เต็ม",
]
/// Read once, when the game starts. The rest change in the running game (front_ios.m dm_setting_live).
private let restartSettings: Set<String> = ["DM_FPS_TARGET", "DM_RENDER_SCALE", "DM_OPMODE", "DM_LANG", "DM_ANISO", "DM_FPS_HOLD", "DM_METAL_HUD", "DM_PAD_LABELS"]
private let restartText = "↻ มีผลเมื่อเปิดเกมใหม่"
private let groupNames = ["Picture": "ปรับภาพ", "Game": "เกม", "Controls": "การควบคุม", "Performance": "ประสิทธิภาพ"]

private enum Page: String { case play, files, mods, set, donate, about, memory, key, update }

// MARK: - Settings

private struct SettingGroup: Identifiable { let id: String; var rows: [Setting] }
private extension LauncherModel {
    /// The rows as they are drawn: what changes the picture first, then the project's own headings.
    var groups: [SettingGroup] {
        var out = ["Picture", "Game", "Controls", "Performance"].map { SettingGroup(id: $0, rows: []) }
        for s in settings where shown(s) {
            let picture = s.env.hasPrefix("DM_PIC") || ["DM_PRESENT_UPSCALE", "DM_ANISO", "DM_TV"].contains(s.env)
            out[picture ? 0 : out.firstIndex { $0.id == (s.section ?? "Controls") } ?? 1].rows.append(s)
        }
        return out.filter { !$0.rows.isEmpty }
    }
}

private struct ThaiSettingRow: View {
    let s: Setting
    @ObservedObject var m: LauncherModel
    private var value: String { m.values[s.env] ?? s.def }

    var body: some View {
        let locked = m.fromFile.contains(s.env)
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(settingNames[s.env] ?? s.label)
                if restartSettings.contains(s.env) { Text(restartText).font(.caption).foregroundStyle(Look.restart) }
                if locked { Text("กำหนดไว้ในไฟล์ env.txt").font(.caption).foregroundStyle(Look.dim) }
            }
            Spacer(minLength: 8)
            control
        }
        .frame(minHeight: 50)
        .disabled(locked || (s.env == "DM_RIGHT_STICK_VISIBLE" && !m.rightStickSettingEnabled))
    }

    @ViewBuilder private var control: some View {
        let name = settingNames[s.env] ?? s.label
        switch s.kind {
        case "choice":
            let options = s.options ?? []
            if options.count <= 3 { segments(options, name) } else {
                Menu {
                    Picker(name, selection: m.binding(s)) { ForEach(options, id: \.[0]) { Text(title($0)).tag($0[0]) } }
                } label: {
                    HStack(spacing: 8) {
                        Text(options.first { $0[0] == value }.map(title) ?? value).lineLimit(1).fixedSize()
                        Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
                    }
                    .font(.subheadline.weight(.medium)).foregroundStyle(Look.text)
                    .padding(.horizontal, 14).frame(minHeight: 36).background(Color.white.opacity(0.16), in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(.plain).fixedSize().accessibilityLabel(name)
                .id(value)   // a menu keeps the width of the word it opened with: a new one for each choice, or a shorter word hangs over the edge
            }
        case "range":
            let number = Binding<Double>(get: { Double(value) ?? 1 }, set: { m.set(s, String(format: "%.2f", $0)) })
            HStack(spacing: 10) {
                Slider(value: number, in: (s.min ?? 0)...(s.max ?? 1), step: s.step ?? 0.05).frame(maxWidth: 150).tint(Look.toggle)
                    .accessibilityLabel(name)
                Text("\(Int((number.wrappedValue * 100).rounded()))%").monospacedDigit().foregroundStyle(Look.soft).frame(width: 50, alignment: .trailing)
            }
        default:
            Toggle(name, isOn: Binding(get: { value == s.onValue }, set: { m.set(s, $0 ? s.onValue : s.offValue) }))
                .labelsHidden().tint(Look.toggle)
        }
    }

    private func title(_ option: [String]) -> String { optionNames[option[1]] ?? option[1] }

    private func segments(_ options: [[String]], _ name: String) -> some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.[0]) { option in
                let on = value == option[0]
                Button { m.set(s, option[0]) } label: {
                    Text(title(option)).font(.subheadline.weight(.medium)).lineLimit(1).fixedSize()
                        .padding(.horizontal, 14).frame(minWidth: 52, minHeight: 36)
                        .foregroundStyle(on ? Look.navy : Look.text)
                        .background(on ? Look.text : .clear, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(name) \(title(option))").accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .fixedSize()   // a row that offers less room would squeeze the wider words against the edge
        .padding(2).background(Color.white.opacity(0.12), in: .capsule)
    }
}

// MARK: - The support QR

/// The owner's PromptPay picture, the same address as the PES 2018 launcher's: it is not in the app, so it can be changed without a new build.
private final class SupportPicture: ObservableObject {
    @Published var image: UIImage?
    @Published var failed = false
    @Published var saved: String?

    func load() {
        guard image == nil else { return }
        failed = false
        URLSession.shared.dataTask(with: supportQR) { data, _, _ in
            let picture = data.flatMap(UIImage.init(data:))
            DispatchQueue.main.async { self.image = picture; self.failed = picture == nil }
        }.resume()
    }

    func save() {
        guard let image else { return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { self.saved = "ยังไม่ได้อนุญาตรูปภาพ" }
                return
            }
            PHPhotoLibrary.shared().performChanges({ PHAssetChangeRequest.creationRequestForAsset(from: image) }) { ok, _ in
                DispatchQueue.main.async { self.saved = ok ? "บันทึกแล้ว" : "บันทึกไม่ได้" }
            }
        }
    }
}

// MARK: - The launcher

/// iOS's file picker, made to hand over copies, as in the owner's other apps. Picking a file where it is (fileImporter) needs a permission that an app signed again by other tools
/// does not always get.
private final class CopyPicker: NSObject, UIDocumentPickerDelegate {
    private static var open: CopyPicker?   // the picker does not hold on to its delegate
    private let done: ([URL]) -> Void
    private init(_ done: @escaping ([URL]) -> Void) { self.done = done }

    static func show(_ done: @escaping ([URL]) -> Void) {
        guard let top = topController() else { return }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true), delegate = CopyPicker(done)
        picker.allowsMultipleSelection = true; picker.delegate = delegate; open = delegate
        top.present(picker, animated: true)
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { Self.open = nil; if !urls.isEmpty { done(urls) } }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { Self.open = nil }
}

// MARK: - The key and the updates (fifa23/access)

private final class KeyGate: ObservableObject {
    @Published var key: License?
    @Published var problem = ""
    @Published var busy = false
    init() { find() }

    func find() {
        do { key = try License.find(in: documents); problem = "" } catch { key = nil; problem = error.localizedDescription }
        fputs("launcher: key: \(key.map { "\($0.id.prefix(8)), ends \($0.expires)" } ?? problem)\n", stderr)
    }
    func take(_ make: () throws -> License) {
        do {
            let new = try make()
            if new.over(at: Date()) { throw License.Problem(new.overText) }
            try new.save(in: documents); key = new; problem = ""
        } catch { problem = error.localizedDescription }
    }
    func remove() { License.remove(in: documents); find() }

    /// Asks the owner's server, then plays; without a good key it says why.
    func check(_ play: @escaping () -> Void, refused: @escaping () -> Void) {
        guard !busy else { return }
        guard let key else { find(); if self.key == nil { refused() } else { check(play, refused: refused) }; return }
        busy = true; problem = ""
        Task { @MainActor in
            let why = await key.check()
            self.busy = false
            if let why { self.problem = why; fputs("launcher: key: \(why)\n", stderr); refused() } else { play() }
        }
    }
}

private final class UpdateModel: ObservableObject {
    enum State { case idle, looking, failed, latest, new }
    /// The number the workflow wrote into the app; 0 without one.
    static let build: Int = {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("dm/build.txt"), let n = try? String(contentsOf: url, encoding: .utf8) else { return 0 }
        return Int(n.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }()
    @Published var state = State.idle
    @Published var list: UpdateList?
    @Published var part: Double?   // of the IPA, while it is fetched
    @Published var amount = ""
    @Published var problem = ""
    @Published var stored = false
    private var download: IPADownload?
    private var resume: Data?

    /// found: there is a newer build that the player did not skip.
    func look(_ found: (() -> Void)? = nil) {
        guard state != .looking, download == nil else { return }
        state = .looking
        Task { @MainActor in
            let list = await UpdateList.load()
            self.list = list
            guard let list else { self.state = .failed; return }
            guard list.build > Self.build else { self.state = .latest; IPAFile.clear(); return }
            self.state = .new; self.stored = FileManager.default.fileExists(atPath: IPAFile.place(list.build).path)
            if Self.build > 0, defaults.integer(forKey: "update.skip") != list.build { found?() }
        }
    }
    func skip() { if let list { defaults.set(list.build, forKey: "update.skip") } }

    func fetch() {
        guard download == nil, let list, let ipa = list.ipa else { return }
        part = 0; amount = "กำลังเชื่อมต่อ…"; problem = ""
        download = IPADownload(list, from: ipa, resume: resume) { [weak self] done, all in
            self?.part = all > 0 ? Double(done) / Double(all) : 0
            self?.amount = all > 0 ? String(format: "%.0f / %.0f MB", Double(done) / 1e6, Double(all) / 1e6) : String(format: "%.0f MB", Double(done) / 1e6)
        } done: { [weak self] end, rest in
            guard let self else { return }
            self.download = nil; self.part = nil; self.resume = rest
            switch end {
            case .stored: self.stored = true; self.share()
            case .wrong: self.problem = "ไฟล์ที่ได้มาไม่ถูกต้อง ลองใหม่ หรือใช้หน้าดาวน์โหลดแทน"
            case .failed: self.problem = "โหลดไม่สำเร็จ ตรวจสอบอินเทอร์เน็ตและพื้นที่ว่างแล้วลองใหม่"
            }
        }
    }
    func stop() { download?.cancel(); download = nil; part = nil }

    /// To the player's signing app.
    func share() {
        guard let list, let top = topController() else { return }
        let sheet = UIActivityViewController(activityItems: [IPAFile.place(list.build)], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        sheet.popoverPresentationController?.permittedArrowDirections = []
        top.present(sheet, animated: true)
    }
}

private func topController() -> UIViewController? {
    var top = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
    while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
    return top
}

// In the system library, without a public header.
@_silgen_name("csops") private func csops(_ pid: pid_t, _ operation: UInt32, _ buffer: UnsafeMutableRawPointer, _ size: Int) -> Int32

/// How much memory iOS lets the app use, and whether its signature raises that.
private struct MemoryAllowance {
    let limit, used: Double, raised: Bool
    var title: String { raised ? "ปลดแรมแล้ว" : "ยังไม่ปลดแรม" }

    init() {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let known = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        } == KERN_SUCCESS
        used = known ? Double(info.phys_footprint) : 0
        limit = Double(os_proc_available_memory()) + used
        raised = Self.signed
    }

    /// The entitlements in the signature are a property list behind a magic number and the length; the signature does not change while the app runs.
    private static let signed: Bool = {
        var blob = [UInt8](repeating: 0, count: 64 * 1024)
        guard blob.withUnsafeMutableBytes({ csops(getpid(), 7, $0.baseAddress!, $0.count) }) == 0 else { return false }   // CS_OPS_ENTITLEMENTS_BLOB
        let length = min(blob[4..<8].reduce(0) { $0 << 8 | Int($1) }, blob.count)
        guard length > 8, let list = try? PropertyListSerialization.propertyList(from: Data(blob[8..<length]), format: nil) as? [String: Any] else { return false }
        return list["com.apple.developer.kernel.increased-memory-limit"] as? Bool == true
    }()
}
/// The free disk space when it is too little, else nil. On a phone whose limit is under one and a half times the game's 3.2 GB pool, part of the game's memory is in files (guest_file.h, GF_START_FREE);
/// without room for them iOS ends the app while a match loads.
private func lowDisk(_ memory: MemoryAllowance) -> Double? {
    if let test = ProcessInfo.processInfo.environment["PREVIEW_DISK"].flatMap(Double.init) { return test * 1_073_741_824 }
    var fs = statfs()
    guard memory.limit - memory.used < 4.8 * 1_073_741_824, statfs(NSHomeDirectory(), &fs) == 0 else { return nil }
    let free = Double(fs.f_bavail) * Double(fs.f_bsize)
    return free < 2.5 * 1_073_741_824 ? free : nil
}
private func gigabytes(_ bytes: Double) -> String { String(format: "%.1f GB", bytes / 1_073_741_824) }

private struct LauncherView: View {
    @ObservedObject var m: LauncherModel
    let play: () -> Void
    @State private var memory = MemoryAllowance()
    @State private var page = Page(rawValue: ProcessInfo.processInfo.environment["DM_LAUNCHER_PAGE"] ?? "") ?? .play
    @StateObject private var resources = ResourceScan()
    @StateObject private var picture = SupportPicture()
    @State private var picking = false
    @StateObject private var mods = ModList()
    @StateObject private var gate = KeyGate()
    @StateObject private var update = UpdateModel()
    @State private var code = ""
    @State private var warningDisk = false
    @State private var tooFull = 0.0
    @State private var typing = false   // the alert for a key code
    @State private var removingKey = false
    @State private var pickingModFolder = false
    @State private var deleting: String?
    @State private var unread = 0   // chat messages since the page was last open
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var ready: Bool { resources.external ? resources.ready : bundledProblem == nil }

    var body: some View {
        GeometryReader { g in
            let phone = g.size.height < 600
            ZStack(alignment: .topLeading) {
                ball(g.size, phone)
                    .blur(radius: page == .play ? 0 : phone ? 14 : 22)   // an open page puts the picture out of focus
                    .brightness(page == .play ? 0 : -0.12)
                    .scaleEffect(page == .play || reduceMotion ? 1 : 1.05)
                    .animation(.easeOut(duration: 0.35), value: page)
                left(phone)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(.leading, phone ? 4 : 56).padding(.bottom, phone ? 10 : 48)
                if page != .play {
                    panel(phone)
                        .frame(width: min(phone ? 440 : 540, g.size.width * 0.52))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(.top, phone ? 70 : 104).padding(.bottom, phone ? 4 : 40).padding(.trailing, phone ? 0 : 40)
                        .transition(.opacity)
                }
                tabs(phone)
                    .frame(maxWidth: .infinity, alignment: phone ? .trailing : .center)
                    .padding(.top, phone ? 12 : 28)
                if !phone {
                    Button { show(.about) } label: { Image(systemName: "info").font(.title3.weight(.medium)).frame(width: 52, height: 52).contentShape(.circle) }
                        .buttonStyle(.plain).glassEffect(.regular.tint(Look.glass).interactive(), in: .circle)
                        .accessibilityLabel("เกี่ยวกับแอป")
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 28).padding(.trailing, 40)
                }
            }
        }
        .background { ground.ignoresSafeArea() }
        .alert("ใส่โค้ดคีย์", isPresented: $typing) {
            TextField("FIFA23-…", text: $code).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.done).onSubmit(takeCode)
            Button("ใส่คีย์", action: takeCode)
            Button("ยกเลิก", role: .cancel) { code = "" }
        }
        .foregroundStyle(Look.text)
        .environment(\.locale, Locale(identifier: "th"))
        .preferredColorScheme(.dark)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("FFChatUnread"))) { unread = $0.object as? Int ?? 0 }
        .task {
            chatStart()
            if resources.external { resources.rescan() }
            fputs("launcher: memory: \(memory.raised ? "raised" : "not raised"), limit \(gigabytes(memory.limit)) of \(gigabytes(Double(ProcessInfo.processInfo.physicalMemory)))\n", stderr)
            mods.takeDropped()
            if ProcessInfo.processInfo.environment["PREVIEW_TYPING"] == "1" { typing = true }
            if ProcessInfo.processInfo.environment["PREVIEW_DISK"] != nil, let free = lowDisk(memory) { tooFull = free; warningDisk = true }
            update.look { if page == .play { withAnimation(.easeOut(duration: 0.18)) { page = .update } } }
            while !Task.isCancelled {
                memory = MemoryAllowance()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func start() {
        gate.check({ if resources.external { resources.verify(play) } else { play() } }, refused: { withAnimation(.easeOut(duration: 0.18)) { page = .key } })
    }
    private func show(_ next: Page) { withAnimation(.easeOut(duration: 0.18)) { page = page == next ? .play : next } }

    // MARK: background

    private var ground: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                RadialGradient(stops: [.init(color: Color(red: 0.29, green: 0.36, blue: 1), location: 0),
                                       .init(color: Color(red: 0.173, green: 0.157, blue: 0.81), location: 0.36),
                                       .init(color: Color(red: 0.078, green: 0.059, blue: 0.47), location: 0.72),
                                       .init(color: Color(red: 0.047, green: 0.035, blue: 0.314), location: 1)],
                               center: UnitPoint(x: 0.76, y: 0.40), startRadius: 0, endRadius: w * 0.95)
                RadialGradient(colors: [Color(red: 1, green: 0.16, blue: 0.67).opacity(0.85), .clear],
                               center: UnitPoint(x: 1.04, y: 1.04), startRadius: 0, endRadius: w * 0.5)
            }
        }
    }

    private static func picture(_ name: String) -> UIImage? { Bundle.main.path(forResource: name, ofType: "webp").flatMap(UIImage.init(contentsOfFile:)) }
    private static let ballPicture = picture("fifa23-ball"), titlePicture = picture("fifa23-title")

    @ViewBuilder private func ball(_ size: CGSize, _ phone: Bool) -> some View {
        if let image = Self.ballPicture {
            let side = size.height * (phone ? 1.16 : 1.10)
            Image(uiImage: image).resizable().frame(width: side, height: side)
                .shadow(color: Color(red: 0.016, green: 0.012, blue: 0.157).opacity(0.55), radius: 28, x: -18, y: 26)
                .position(x: size.width * (phone ? 0.74 : 0.84), y: size.height * (phone ? 0.52 : 0.60))
                .accessibilityHidden(true)
        }
    }

    // MARK: the left column

    private func left(_ phone: Bool) -> some View {
        VStack(alignment: .leading, spacing: phone ? 12 : 22) {
            if let title = Self.titlePicture {
                Image(uiImage: title).resizable().scaledToFit().frame(width: phone ? 340 : 470)
                    .shadow(color: Look.navy.opacity(0.45), radius: 14, y: 10)
                    .accessibilityLabel("FIFA 23 Legacy Edition").accessibilityAddTraits(.isHeader)
            }
            HStack(spacing: 12) {
                Text(status).foregroundStyle(Look.soft)
                Button { show(.memory) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: memory.raised ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        Text("\(memory.title) · \(gigabytes(memory.limit))")
                    }.foregroundStyle(memory.raised ? Look.mint : Look.restart).padding(.vertical, 8).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityHint("ดูว่าแอปใช้แรมได้เท่าไร")
            }.font(.system(size: phone ? 16 : 20)).lineLimit(1).minimumScaleFactor(0.8)
            Button {
                if !ready { withAnimation(.easeOut(duration: 0.18)) { page = .files } }
                else if let free = lowDisk(memory) { tooFull = free; warningDisk = true }
                else { start() }
            } label: {
                HStack(spacing: 12) {
                    if resources.busy || gate.busy { ProgressView().tint(Look.navy) } else if ready { Image(systemName: "play.fill") }
                    Text(resources.busy ? "กำลังตรวจไฟล์…" : gate.busy ? "กำลังตรวจคีย์…" : ready ? "เล่นเกม" : "เลือกไฟล์เกม")
                }
                .font(.system(size: phone ? 21 : 26, weight: .semibold)).foregroundStyle(Look.navy)
                .frame(width: phone ? 260 : 340, height: phone ? 58 : 76)
                .background(Look.mint, in: .capsule).contentShape(.capsule)
                .shadow(color: Look.navy.opacity(0.5), radius: 20, y: 12)
            }
            .buttonStyle(.plain).disabled(resources.busy || mods.busy || gate.busy)
            .alert("พื้นที่ว่างในเครื่องไม่พอ", isPresented: $warningDisk) {
                Button("ยกเลิก", role: .cancel) {}
                Button("เล่นต่อ") { start() }
            } message: { Text("เหลือ \(gigabytes(tooFull)) เกมอาจเด้งตอนโหลดแมตช์ ลบไฟล์ในเครื่องให้ว่างอย่างน้อย 3 GB แล้วเปิดแอปใหม่") }
            HStack(spacing: 10) {
                Button { show(.donate) } label: { pill("สนับสนุน", "heart", phone) }.buttonStyle(.plain)
                Link(destination: contactPage) { pill("ติดต่อสอบถาม", "message", phone) }.buttonStyle(.plain)
                Button { showReport(playing: false) } label: { pill("แจ้งบัค", "ladybug", phone) }.buttonStyle(.plain)
            }
            HStack(spacing: 10) {
                Button { show(.update); update.look() } label: { pill(update.state == .new ? "มีอัปเดตใหม่" : "อัปเดต", update.state == .new ? "arrow.down.circle.fill" : "arrow.down.circle", phone, lit: update.state == .new) }.buttonStyle(.plain)
                Button { show(.key) } label: { pill("คีย์", gate.key == nil ? "key" : "key.fill", phone) }.buttonStyle(.plain).accessibilityHint(gate.key == nil ? "ยังไม่มีคีย์" : "มีคีย์แล้ว")
                Button { chatShow(0) } label: { pill(unread > 99 ? "แชท 99+" : unread > 0 ? "แชท \(unread)" : "แชท", "bubble.left.and.bubble.right.fill", phone, lit: unread > 0) }.buttonStyle(.plain)
                    .accessibilityHint(unread > 0 ? "มี \(unread) ข้อความใหม่" : "คุยกับผู้เล่น FIFA 23 และ PES 2018")
                Button { show(.about) } label: {
                    Text("by JPCPhone").font(.footnote).foregroundStyle(Look.dim).frame(minHeight: 44).contentShape(.rect)
                }.buttonStyle(.plain)
            }
        }
    }

    private func pill(_ title: String, _ symbol: String, _ phone: Bool, lit: Bool = false) -> some View {
        Label(title, systemImage: symbol).foregroundStyle(lit ? Look.mint : Look.text).font(.system(size: phone ? 15 : 17, weight: .medium)).lineLimit(1).fixedSize()
            .padding(.horizontal, phone ? 16 : 22).frame(height: phone ? 44 : 52).contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
    }

    private var status: String {
        if resources.busy { return "กำลังตรวจไฟล์เกม" }
        return ready ? "ไฟล์เกมพร้อม" : resources.report?.state == .missingKeys ? "ขาดไฟล์ prod.keys" : resources.external ? "เลือกไฟล์เกมก่อนเริ่มเล่น" : "ไฟล์ในแอปไม่ครบ"
    }

    // MARK: tabs

    private func tabs(_ phone: Bool) -> some View {
        HStack(spacing: 2) {
            tab(.play, "เล่น", "soccerball", phone); tab(.files, "ไฟล์เกม", "folder", phone); tab(.mods, "มอด", "puzzlepiece.extension", phone); tab(.set, "ตั้งค่า", "slider.horizontal.3", phone)
        }
        .padding(4).glassEffect(.regular.tint(Look.glass), in: .capsule)
    }

    private func tab(_ to: Page, _ title: String, _ symbol: String, _ phone: Bool) -> some View {
        let on = page == to
        return Button { withAnimation(.easeOut(duration: 0.18)) { page = to } } label: {
            Label(title, systemImage: symbol).font(.system(size: phone ? 15 : 16, weight: .medium)).lineLimit(1).fixedSize()
                .padding(.horizontal, phone ? 16 : 20).frame(height: 44)
                .foregroundStyle(on ? Look.navy : Look.text).background(on ? Look.text : .clear, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: panels

    private func panel(_ phone: Bool) -> some View {
        ViewThatFits(in: .vertical) {
            content(phone)
            ScrollView { content(phone) }.scrollIndicators(.hidden)
        }
        .clipShape(.rect(cornerRadius: phone ? 30 : 38))
        .glassEffect(.regular.tint(Look.glass), in: .rect(cornerRadius: phone ? 30 : 38))
    }

    private func content(_ phone: Bool) -> some View {
        VStack(alignment: .leading, spacing: phone ? 10 : 14) {
            switch page {
            case .files: files(phone)
            case .mods: modPage(phone)
            case .set: settings(phone)
            case .donate: donate(phone)
            case .about: about(phone)
            case .memory: memoryPage(phone)
            case .key: keyPage(phone)
            case .update: updatePage(phone)
            case .play: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(phone ? 16 : 26)
    }

    private func heading(_ title: String, _ phone: Bool) -> some View {
        Text(title).font(.system(size: phone ? 20 : 28, weight: .semibold)).accessibilityAddTraits(.isHeader)
    }

    private func box<C: View>(_ phone: Bool, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(spacing: 0, content: rows).padding(.horizontal, phone ? 16 : 20).background(Look.row, in: .rect(cornerRadius: phone ? 20 : 24))
    }
    private var line: some View { Look.line.frame(height: 1) }


    @ViewBuilder private func settings(_ phone: Bool) -> some View {
        if !phone { heading("ตั้งค่า", phone) }   // on a phone the lit tab right above names the page
        Text("ตั้งก่อนกดเล่น มีผลทุกข้อ ข้อที่มีป้าย ↻ ถ้าเปลี่ยนระหว่างเล่นต้องเปิดเกมใหม่").font(.footnote).foregroundStyle(Look.restart)
        ForEach(m.groups) { group in
            Text(groupNames[group.id] ?? group.id).font(.subheadline.weight(.medium)).foregroundStyle(Look.dim)
            box(phone) {
                ForEach(Array(group.rows.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { line }
                    ThaiSettingRow(s: s, m: m)
                }
            }
        }
        Text("ถ้าเกมไม่มีเสียง ให้ปิดโหมดเงียบของเครื่องแล้วเพิ่มเสียง").font(.footnote).foregroundStyle(Look.soft)
    }

    @ViewBuilder private func files(_ phone: Bool) -> some View {
        if !phone { heading("ไฟล์เกมของคุณ", phone) }
        if resources.external {
            box(phone) {
                ForEach(ResourceRole.allCases, id: \.self) { role in
                    if role != .base { line }
                    fileRow(role)
                }
            }
            if !choices.isEmpty { choicesBox(phone) }
            if !resources.busy, resources.report?.state == .missingKeys {   // the game files cannot be told apart without it
                Text(resources.report?.keyFiles.isEmpty == false ? "ไฟล์ prod.keys นี้ใช้ไม่ได้ ให้ดึงจาก Switch ของตัวเองใหม่"
                     : "ขาดไฟล์ prod.keys แอปจึงยังอ่านไฟล์เกมไม่ได้ ถึงจะเลือกไฟล์เกมแล้ว ให้วางไว้ในโฟลเดอร์ FIFA 23 หรือกดเลือกไฟล์เกมแล้วเลือก prod.keys")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Look.pink)
            }
            Button { picking = true } label: {
                Label("เลือกไฟล์เกม", systemImage: "folder.badge.plus").font(.body.weight(.semibold)).foregroundStyle(Look.navy)
                    .frame(maxWidth: .infinity, minHeight: phone ? 46 : 54).background(Look.mint, in: .capsule).contentShape(.capsule)
            }.buttonStyle(.plain).disabled(resources.busy)
                .fileImporter(isPresented: $picking, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                    if case .success(let urls) = result, !urls.isEmpty { resources.pick(urls) }
                }
            if !resources.refused.isEmpty {
                Text("ใช้ไม่ได้: \(resources.refused) ต้องเป็นไฟล์ .xci, .nsp หรือ prod.keys ที่ไม่ได้บีบอัด").font(.subheadline).foregroundStyle(Look.pink)
            }
            Text("เลือกพร้อมกันได้หลายไฟล์ แอปอ่านจากที่เดิมโดยไม่คัดลอก จึงอย่าย้ายหรือลบไฟล์").font(.subheadline).foregroundStyle(Look.soft)
            HStack(spacing: 10) {
                smallButton("ค้นหาอีกครั้ง", "arrow.clockwise") { resources.rescan() }
                if !PickedFiles.isEmpty { smallButton("ล้างไฟล์ที่เลือก", "xmark") { resources.forget() } }
            }
            if !resources.busy, let report = resources.report, !resources.ready || !report.notes.isEmpty {
                DisclosureGroup("รายละเอียดสำหรับแจ้งปัญหา") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(resources.message)
                        ForEach(Array(report.notes.prefix(20).enumerated()), id: \.offset) { Text($0.element) }
                    }.font(.caption).foregroundStyle(Look.soft).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }.font(.subheadline).tint(Look.text)
            }
        } else {
            Text(bundledProblem == nil ? "ไฟล์เกมอยู่ในแอปแล้ว" : "ไฟล์ในแอปไม่ครบ ให้ติดตั้งแอปใหม่").foregroundStyle(Look.soft)
        }
    }

    /// The owner's WWE 2K17 app shows the same: whether the signature lets the app use more memory, how much that is, and what to do about it.
    @ViewBuilder private func keyPage(_ phone: Bool) -> some View {
        heading("คีย์เข้าเล่น", phone)
        if let key = gate.key {
            box(phone) {
                aboutRow("คีย์ของ", key.holder); line
                aboutRow("ใช้ได้ถึง", key.expires == "never" ? "ตลอด" : key.expires)
            }
        }
        if !gate.problem.isEmpty { Text(gate.problem).font(.subheadline.weight(.medium)).foregroundStyle(Look.pink) }
        if gate.key == nil { Text("วางโค้ดที่ขึ้นต้นด้วย FIFA23- ที่ได้รับจาก JPCPhone").font(.subheadline).foregroundStyle(Look.soft) }
        // The typing itself is in an alert: a field in the panel would be under a phone's keyboard, and one in ViewThatFits is made anew, and loses the keyboard, each time the room changes
        Button { typing = true } label: {
            Label("แตะเพื่อพิมพ์โค้ด FIFA23-…", systemImage: "keyboard").foregroundStyle(Look.soft).lineLimit(1).frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .padding(.horizontal, 16).background(Color.white.opacity(0.12), in: .capsule).contentShape(.capsule)
        }.buttonStyle(.plain)
        HStack(spacing: 10) {
            PasteButton(payloadType: String.self) { words in if let word = words.first { DispatchQueue.main.async { code = word; takeCode() } } }.labelStyle(.titleAndIcon).buttonBorderShape(.capsule).tint(Color.white.opacity(0.25))
            smallButton("เลือกไฟล์คีย์", "folder") {
                CopyPicker.show { urls in
                    gate.take { try License(text: String(contentsOf: urls[0], encoding: .utf8)) }
                    urls.forEach { try? FileManager.default.removeItem(at: $0) }
                }
            }
            if gate.key != nil { smallButton("ลบคีย์", "trash") { removingKey = true } }
        }
        .confirmationDialog("ลบคีย์ออกจากเครื่องนี้", isPresented: $removingKey, titleVisibility: .visible) { Button("ลบคีย์", role: .destructive) { gate.remove() } }
        Text("แอปตรวจคีย์กับเซิร์ฟเวอร์ตอนกดเล่นเกม จึงต้องต่ออินเทอร์เน็ต คีย์ที่ไม่มีวันหมดอายุเล่นแบบไม่มีเน็ตได้ 7 วันหลังตรวจครั้งล่าสุด").font(.footnote).foregroundStyle(Look.soft)
    }
    private func takeCode() { let word = code; if word.isEmpty { return }; gate.take { try License(pasted: word) }; if gate.problem.isEmpty { code = "" } }

    @ViewBuilder private func updatePage(_ phone: Bool) -> some View {
        heading(update.state == .new ? "มีอัปเดตใหม่" : "อัปเดต", phone)
        box(phone) {
            aboutRow("บิ้วในเครื่องนี้", UpdateModel.build > 0 ? "\(UpdateModel.build)" : "-")
            if let list = update.list { line; aboutRow("บิ้วล่าสุด", "\(list.build)") }
        }
        switch update.state {
        case .looking: ProgressView("กำลังตรวจอัปเดต…").tint(Look.text)
        case .failed: Text("ตรวจอัปเดตไม่สำเร็จ ลองใหม่อีกครั้ง").foregroundStyle(Look.pink)
        case .latest: Label("เป็นบิ้วล่าสุดแล้ว", systemImage: "checkmark.circle.fill").foregroundStyle(Look.mint)
        case .new: newBuild(phone)
        case .idle: EmptyView()
        }
        if update.part == nil, update.state != .looking { smallButton("ตรวจอัปเดตอีกครั้ง", "arrow.clockwise") { update.look() } }
    }

    @ViewBuilder private func newBuild(_ phone: Bool) -> some View {
        if let list = update.list {
            if !list.notes.isEmpty { Text(list.notes).foregroundStyle(Look.soft) }
            if let part = update.part {
                ProgressView(value: min(part, 1)) { Text("กำลังโหลด… เปิดแอปค้างไว้จนเสร็จ") } currentValueLabel: { Text(update.amount).monospacedDigit() }.tint(Look.mint)
                smallButton("ยกเลิก", "xmark") { update.stop() }
            } else {
                if list.ipa != nil {
                    Button { update.stored ? update.share() : update.fetch() } label: {
                        Label(update.stored ? "ส่งไปแอปเซ็น" : "โหลดในแอป", systemImage: update.stored ? "square.and.arrow.up" : "arrow.down").font(.body.weight(.semibold)).foregroundStyle(Look.navy)
                            .frame(maxWidth: .infinity, minHeight: phone ? 46 : 54).background(Look.mint, in: .capsule).contentShape(.capsule)
                    }.buttonStyle(.plain)
                }
                if let link = list.page {
                    HStack(spacing: 10) {
                        smallButton("เปิดหน้าดาวน์โหลด", "safari") { UIApplication.shared.open(link) }
                        smallButton("คัดลอกลิงก์", "doc.on.doc") { UIPasteboard.general.string = link.absoluteString }
                    }
                }
                smallButton("ข้ามบิ้วนี้", "forward.end") { update.skip(); show(.update) }
            }
            if !update.problem.isEmpty { Text(update.problem).font(.subheadline).foregroundStyle(Look.pink) }
            Text("เซ็นด้วยใบเซ็นเดิมและ bundle id เดิม แล้วติดตั้งทับ เซฟและไฟล์เกมจะอยู่ครบ อย่าลบแอปเก่าก่อน\nbundle id: \(Bundle.main.bundleIdentifier ?? "-")").font(.footnote).foregroundStyle(Look.restart)
        }
    }

    @ViewBuilder private func memoryPage(_ phone: Bool) -> some View {
        Label(memory.title, systemImage: memory.raised ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .font(.system(size: phone ? 20 : 28, weight: .semibold)).foregroundStyle(memory.raised ? Look.mint : Look.restart).accessibilityAddTraits(.isHeader)
        box(phone) {
            aboutRow("แรมของเครื่อง", gigabytes(Double(ProcessInfo.processInfo.physicalMemory))); line
            aboutRow("แอปนี้ใช้ได้สูงสุด", gigabytes(memory.limit)); line
            aboutRow("ใช้อยู่ตอนนี้", gigabytes(memory.used))
        }
        Text(memory.raised ? "แอปนี้มีสิทธิ์ใช้แรมเพิ่มแล้ว ไม่ต้องทำอะไรอีก ทุกครั้งที่ลงบิ้วใหม่ให้เซ็นด้วยใบรับรองเดิม แล้วกลับมาดูหน้านี้อีกครั้ง"
                           : "ยังเปิดเกมได้ แต่มีโอกาสเด้งมากกว่า โดยเฉพาะเครื่องแรม 4 GB ให้ปิดแอปอื่นก่อนเล่น และตั้งโหมดเครื่องเป็นพกพา").foregroundStyle(Look.soft)
        memoryNote("ปลดแรมคืออะไร", "iOS กำหนดว่าแต่ละแอปใช้แรมได้เท่าไร ถ้าใช้เกิน iOS จะปิดแอปทันที เห็นเป็นเกมเด้งออกโดยไม่มีข้อความ การปลดแรมคือเซ็นแอปด้วยสิทธิ์ Increased Memory Limit ของ Apple ให้แอปใช้แรมได้มากขึ้น ไม่ได้เพิ่มแรมของเครื่อง และไม่ต้องเจลเบรก")
        if !memory.raised {
            memoryNote("วิธีปลดแรม", """
            1. ESign กับใบรับรองที่ซื้อมา: ถามผู้ขายว่าใบรองรับ Increased Memory Limit หรือไม่ ถ้าไม่รองรับต้องเปลี่ยนใบ ตั้งค่าใน ESign อย่างเดียวไม่พอ
            2. บัญชี Apple Developer ของตัวเอง: เปิด Increased Memory Limit ใน App ID ของแอปนี้ สร้าง provisioning profile ใหม่ แล้วนำเข้า ESign
            3. SideStore กับ Apple ID ฟรี: ใช้แอป GetMoreRam เพิ่ม Increased Memory Limit ให้ App ID ของแอปนี้
            จากนั้นเซ็นแล้วลงทับตัวเดิม ไฟล์เกมและเซฟยังอยู่ แล้วเปิดหน้านี้เช็กอีกครั้ง
            """)
        }
    }

    private func memoryNote(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold)); Text(text).font(.subheadline).foregroundStyle(Look.soft)
        }
    }

    @ViewBuilder private func modPage(_ phone: Bool) -> some View {
        if !phone { heading("มอด", phone) }
        if mods.mods.isEmpty {
            Text("ยังไม่มีมอด").foregroundStyle(Look.soft).frame(maxWidth: .infinity, minHeight: 56).background(Look.row, in: .rect(cornerRadius: phone ? 20 : 24))
        } else {
            box(phone) {
                ForEach(Array(mods.mods.enumerated()), id: \.element.id) { i, mod in
                    if i > 0 { line }
                    modRow(mod, first: i == 0)
                }
            }.disabled(mods.busy)
        }
        Button { CopyPicker.show { mods.add($0, copies: true) } } label: {
            HStack(spacing: 10) {
                if mods.busy { ProgressView().tint(Look.navy) } else { Image(systemName: "plus") }
                Text(mods.busy ? "กำลังทำงาน…" : "เพิ่มมอด")
            }
            .font(.body.weight(.semibold)).foregroundStyle(Look.navy)
            .frame(maxWidth: .infinity, minHeight: phone ? 46 : 54).background(Look.mint, in: .capsule).contentShape(.capsule)
        }.buttonStyle(.plain).disabled(mods.busy)
            .confirmationDialog("ลบมอดนี้ออกจากแอป", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { name in
                Button("ลบ \(name)", role: .destructive) { mods.change { try ModList.store.remove(name) } }
            }
        if !mods.problem.isEmpty { Text(mods.problem).font(.subheadline).foregroundStyle(Look.pink) }
        smallButton("เพิ่มจากโฟลเดอร์", "folder") { pickingModFolder = true }
            .fileImporter(isPresented: $pickingModFolder, allowedContentTypes: [.folder], allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): if !urls.isEmpty { mods.add(urls, copies: false) }
                case .failure(let error): mods.change { throw error }
                }
            }
        Text("เลือกไฟล์ .zip หรือไฟล์ .big ของ FIFA 23 บน Switch หรือวางไฟล์ .zip ในโฟลเดอร์ mods ของแอปนี้ผ่านแอปไฟล์แล้วเปิดแอปใหม่ แอปไม่แก้ไฟล์เกมเดิม ปิดมอดแล้วเกมกลับเป็นปกติ").font(.subheadline).foregroundStyle(Look.soft)
        if mods.mods.count > 1 { Text("ถ้ามอดแก้ไฟล์เดียวกัน เกมใช้ของตัวที่อยู่บนกว่า").font(.subheadline).foregroundStyle(Look.soft) }
    }

    private func modRow(_ mod: Mod, first: Bool) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(mod.name).font(.body.weight(.medium)).lineLimit(1)
                Text("\(mod.files) ไฟล์ · " + ByteCountFormatter.string(fromByteCount: mod.size, countStyle: .file)).font(.footnote).foregroundStyle(Look.soft)
            }
            Spacer(minLength: 8)
            Menu {
                if !first { Button("ย้ายขึ้นบนสุด", systemImage: "arrow.up.to.line") { mods.change { ModList.store.first(mod.name) } } }
                Button("ลบ", systemImage: "trash", role: .destructive) { deleting = mod.name }
            } label: { Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Look.text).frame(width: 44, height: 44).contentShape(.rect) }
                .buttonStyle(.plain).accessibilityLabel("ตัวเลือกของ \(mod.name)")
            Toggle(mod.name, isOn: Binding(get: { mod.on }, set: { on in mods.change { ModList.store.set(mod.name, on: on) } })).labelsHidden().tint(Look.toggle)
        }.frame(minHeight: 62)
    }

    private func smallButton(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.body.weight(.medium)).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 44).background(Color.white.opacity(0.16), in: .capsule).contentShape(.capsule)
        }.buttonStyle(.plain).disabled(resources.busy)
    }

    /// Several files fit, or the update is for another build: the player picks.
    private func choicesBox(_ phone: Bool) -> some View {
        box(phone) {
            Text(resources.report?.state == .updateMismatch ? "ไฟล์อัปเดตไม่ตรงกับแอปนี้ เลือกว่าจะใช้อะไร" : "พบไฟล์มากกว่าหนึ่งชุด เลือกชุดที่จะใช้")
                .font(.subheadline).foregroundStyle(Look.pink).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            ForEach(choices) { combination in
                line
                Button { resources.choose(combination) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(combination.update?.name ?? combination.base.name).lineLimit(1)
                            Text(combination.update == nil ? "ตัวเกมอย่างเดียว" : "ตัวเกมกับอัปเดตนี้").font(.caption).foregroundStyle(Look.soft)
                        }
                        Spacer()
                        if combination.id == resources.chosen?.id { Image(systemName: "checkmark").foregroundStyle(Look.mint) }
                    }.frame(minHeight: 52).contentShape(.rect)
                }.buttonStyle(.plain).disabled(resources.busy)
            }
        }
    }

    private var choices: [ResourceCombination] {
        guard let report = resources.report else { return [] }
        return (report.state == .conflict || report.state == .updateMismatch) ? report.combinations : []
    }

    private func file(_ role: ResourceRole) -> ResourceFile? {
        if let chosen = resources.chosen {
            switch role {
            case .base: return chosen.base
            case .update: return chosen.update
            case .keys: return chosen.keys
            }
        }
        guard let report = resources.report else { return nil }
        switch role {
        case .base: return report.bases.first
        case .update: return report.updates.first
        case .keys: return report.keyFiles.first
        }
    }

    private func fileRow(_ role: ResourceRole) -> some View {
        let found = file(role), optional = role == .update
        let hint = role == .base ? "ไฟล์ .xci หรือ .nsp" : optional ? "ไม่มีก็เล่นได้" : "ไฟล์ prod.keys"
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(role.label).font(.body.weight(.medium))
                Text(found == nil ? hint : resources.shown(found)).font(.footnote).foregroundStyle(Look.soft).lineLimit(2)
            }
            Spacer(minLength: 8)
            if resources.busy { ProgressView() } else {
                Text(found != nil ? (resources.ready ? "พร้อม" : "พบแล้ว") : optional ? "ยังไม่มี" : "ยังไม่พบ")
                    .font(.callout.weight(.medium)).foregroundStyle(found != nil ? Look.mint : optional ? Look.soft : Look.pink)
            }
        }.frame(minHeight: 62).accessibilityElement(children: .combine)
    }

    @ViewBuilder private func donate(_ phone: Bool) -> some View {
        let words = phone ? "สนับสนุน\nผมได้ที่นี่ครับ\nขอบคุณครับ ❤️" : "สนับสนุนผมได้ที่นี่ครับ ขอบคุณครับ ❤️"
        SwiftUI.Group {
            if phone {
                HStack(spacing: 18) {
                    qr.frame(width: 256, height: 237)
                    VStack(spacing: 16) { Text(words).font(.headline).multilineTextAlignment(.center); saveButton(phone) }.frame(maxWidth: .infinity)
                }
            } else {
                Text(words).font(.title2.weight(.semibold))
                qr.aspectRatio(933.0 / 864.0, contentMode: .fit)
                saveButton(phone)
            }
        }.onAppear { picture.load() }
    }

    private var qr: some View {
        ZStack {
            Color.white
            if let image = picture.image {
                Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("QR พร้อมเพย์สำหรับสนับสนุน JPCPhone")
            } else if picture.failed {
                Button("โหลดรูปไม่ได้ แตะเพื่อลองใหม่") { picture.load() }.foregroundStyle(Look.navy).padding()
            } else { ProgressView().tint(Look.navy) }
        }.clipShape(.rect(cornerRadius: 18))
    }

    private func saveButton(_ phone: Bool) -> some View {
        Button { picture.save() } label: {
            Label(picture.saved ?? (phone ? "บันทึก" : "บันทึกรูป QR"), systemImage: "square.and.arrow.down").font(.body.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: phone ? 44 : 52).background(Color.white.opacity(0.16), in: .capsule).contentShape(.capsule)
        }.buttonStyle(.plain).disabled(picture.image == nil)
    }

    @ViewBuilder private func about(_ phone: Bool) -> some View {
        heading("เกี่ยวกับแอป", phone)
        box(phone) {
            aboutRow("FIFA 23 Launcher", "by JPCPhone"); line
            aboutRow("รุ่นเกม", (info("CFBundleShortVersionString") as? String) ?? "-"); line
            aboutRow("บิ้ว", UpdateModel.build > 0 ? "\(UpdateModel.build)" : "-"); line
            Link(destination: URL(string: "https://github.com/ohxiaoguang/touchline23")!) { aboutRow("ตัวรันเกม", "Touchline 23 (MIT)") }.buttonStyle(.plain)
        }
        Text("โปรเจกต์อิสระของชุมชน ไม่เกี่ยวข้องกับ EA SPORTS หรือ Nintendo ใช้กับไฟล์เกมของคุณเอง").font(.footnote).foregroundStyle(Look.soft)
    }

    private func aboutRow(_ name: String, _ value: String) -> some View {
        HStack { Text(name); Spacer(); Text(value).foregroundStyle(Look.soft) }.frame(minHeight: 56).contentShape(.rect)
    }
}

extension ResourceRole: CaseIterable {
    public static var allCases: [ResourceRole] { [.base, .update, .keys] }
    var label: String { self == .base ? "ตัวเกม" : self == .update ? "อัปเดต 1.0.3" : "คีย์ของเครื่อง" }
}

/// This app's settings, from dm/launcher.json; nil when it has none.
private func settingsHere() -> [Setting]? {
    guard let url = Bundle.main.resourceURL?.appendingPathComponent("dm/launcher.json"), let data = try? Data(contentsOf: url) else { return nil }
    guard let file = try? JSONDecoder().decode(SettingsFile.self, from: data), !file.settings.isEmpty else { fputs("[RED] launcher: dm/launcher.json cannot be read; starting the game\n", stderr); return nil }
    return file.settings.map(Thai.offer) + [chatButton, padLabels]
}

// MARK: - The gear in the game

@_silgen_name("dm_setting_live") private func settingLive(_ env: UnsafePointer<CChar>, _ value: UnsafePointer<CChar>)

/// The settings page's rows beside the running game. What changes there is saved as on the page, and handed to the game at once where it can take it.
private struct GamePanel: View {
    @ObservedObject var m: LauncherModel
    let close: () -> Void
    @GestureState private var comparing = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Text("ตั้งค่า").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                pill("ค้างดูภาพเดิม").opacity(comparing ? 0.5 : 1)
                    .gesture(DragGesture(minimumDistance: 0).updating($comparing) { _, on, _ in on = true })
                Button { resetPicture() } label: { pill("รีเซ็ตภาพ") }.buttonStyle(.plain)
                Button(action: close) { Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 40, height: 40).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityLabel("ปิดหน้าตั้งค่า")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Button { showReport(playing: true) } label: {
                        Label("แจ้งบัคให้ผู้พัฒนา", systemImage: "ladybug").font(.body.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color.white.opacity(0.16), in: .capsule).contentShape(.capsule)
                    }.buttonStyle(.plain)
                    Text("ทุกข้อมีผลทันที ยกเว้นข้อที่มีป้าย ↻ ต้องปิดเกมแล้วเปิดใหม่").font(.footnote).foregroundStyle(Look.restart)
                    ForEach(m.groups) { group in
                        Text(groupNames[group.id] ?? group.id).font(.subheadline.weight(.medium)).foregroundStyle(Look.dim)
                        VStack(spacing: 0) {
                            ForEach(Array(group.rows.enumerated()), id: \.element.id) { i, s in
                                if i > 0 { Look.line.frame(height: 1) }
                                ThaiSettingRow(s: s, m: m)
                            }
                        }
                        .padding(.horizontal, 14).background(Look.row, in: .rect(cornerRadius: 18))
                    }
                }
            }
            .scrollIndicators(.visible)
        }
        .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 8)
        .foregroundStyle(Look.text)
        .background(Color(red: 0.047, green: 0.043, blue: 0.275).opacity(0.88), in: .rect(cornerRadius: 24))
        .environment(\.colorScheme, .dark)
        .onChange(of: comparing) { _, on in settingLive("DM_PIC_OFF", on ? "1" : "0") }
        .onDisappear { settingLive("DM_PIC_OFF", "0") }
    }

    private func pill(_ text: String) -> some View {
        Text(text).font(.footnote.weight(.medium)).lineLimit(1).fixedSize().padding(.horizontal, 12).frame(minHeight: 34).background(Color.white.opacity(0.16), in: .capsule).contentShape(.capsule)
    }

    /// The colours and the sharpness as the game makes them; the picture's place on the screen stays.
    private func resetPicture() { for s in m.settings where s.env.hasPrefix("DM_PIC_") { m.set(s, s.def) } }
}

/// Lies over the pad: only the gear, the chat button and the open panel take touches, so the game can be played beside them.
private final class GearView: UIView {
    private let gear = UIButton(type: .custom)
    private let chat = Unmanaged<UIView>.fromOpaque(chatBubble()).takeUnretainedValue()
    private let model: LauncherModel
    private weak var parent: UIViewController?
    private var panel: UIHostingController<GamePanel>?
    private var sent: [String: String]
    private var watch: AnyCancellable?

    init(_ settings: [Setting], in parent: UIViewController) {
        model = LauncherModel(settings); sent = model.values; self.parent = parent
        super.init(frame: parent.view.bounds)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        gear.setImage(UIImage(systemName: "gearshape.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)), for: .normal)
        gear.tintColor = .white; gear.backgroundColor = UIColor(white: 0, alpha: 0.35); gear.alpha = 0.7; gear.accessibilityLabel = "ตั้งค่า"
        gear.addTarget(self, action: #selector(toggle), for: .touchUpInside)
        addSubview(gear)
        chat.isHidden = model.values["DM_CHAT"] == "0"; addSubview(chat)
        if !chat.isHidden { chatStart() }
        watch = model.$values.sink { [weak self] values in self?.send(values) }
    }
    required init?(coder: NSCoder) { nil }

    private func send(_ values: [String: String]) {
        for (env, value) in values where sent[env] != value {
            sent[env] = value
            if env == "DM_CHAT" { chat.isHidden = value == "0" } else if !restartSettings.contains(env) { settingLive(env, value) }
        }
    }

    @objc private func toggle() {
        if let panel { panel.willMove(toParent: nil); panel.view.removeFromSuperview(); panel.removeFromParent(); self.panel = nil; return }
        guard let parent else { return }
        let host = UIHostingController(rootView: GamePanel(m: model) { [weak self] in self?.toggle() })
        host.view.backgroundColor = .clear; host.safeAreaRegions = []
        parent.addChild(host); addSubview(host.view); host.didMove(toParent: parent)
        panel = host; setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let safe = bounds.inset(by: superview?.safeAreaInsets ?? .zero), u = min(bounds.height / 430, 1.3), r = 15 * u   // DmGamepad.m's unit and top row: right of the pencil
        gear.frame = CGRect(x: safe.midX + 138 * u - r, y: safe.minY + 22 * u - r, width: 2 * r, height: 2 * r); gear.layer.cornerRadius = r
        chatPlace()
        let height = min(safe.height - 16, 620)
        panel?.view.frame = CGRect(x: safe.minX + 4, y: safe.minY + (safe.height - height) / 2, width: min(460, safe.width * 0.56), height: height)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if let view = panel?.view, view.frame.contains(point) { return super.hitTest(point, with: event) ?? view }
        if !chat.isHidden, chat.frame.insetBy(dx: -4, dy: -4).contains(point) { return chat }
        return gear.frame.insetBy(dx: -6, dy: -6).contains(point) ? gear : nil
    }
}

/// The gear and what is behind it, for front_ios.m to put over the game; nil without a launcher. Its own switch is left to the page before the game.
@_cdecl("dm_game_settings")
public func dmGameSettings(_ viewController: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? {
    guard ProcessInfo.processInfo.environment["DM_LAUNCHER"] != "0", let settings = settingsHere() else { return nil }
    let view = GearView(settings.filter { $0.env != "DM_GEAR" }, in: Unmanaged<UIViewController>.fromOpaque(viewController).takeUnretainedValue())
    return Unmanaged.passRetained(view).autorelease().toOpaque()
}

@_cdecl("dm_show_report") public func dmShowReport() { showReport(playing: true) }   // for the preview

// Shows the launcher over the root view controller and calls done once the settings are in the environment; false (done is not called) when there is no launcher
@_cdecl("dm_show_launcher")
public func dmShowLauncher(_ viewController: UnsafeMutableRawPointer, _ done: @convention(c) () -> Void) -> Bool {
    if ProcessInfo.processInfo.environment["DM_LAUNCHER"] == "0", (try? License.find(in: documents)) != nil { fputs("launcher: off (DM_LAUNCHER=0)\n", stderr); return false }   // not a way around the key
    guard let settings = settingsHere() else { return false }
    let parent = Unmanaged<UIViewController>.fromOpaque(viewController).takeUnretainedValue()
    let model = LauncherModel(settings)
    var host: UIViewController?
    let view = LauncherView(m: model) {
        guard let h = host else { return }
        host = nil
        model.apply()
        ModList.apply()
        h.dismiss(animated: false) { done() }
    }
    let h = UIHostingController(rootView: view)
    h.safeAreaRegions = .container   // not .keyboard: the page stays where it is when a keyboard comes up
    h.modalPresentationStyle = .fullScreen
    host = h
    parent.present(h, animated: false)
    fputs("launcher: \(settings.count) settings shown\n", stderr)
    return true
}
