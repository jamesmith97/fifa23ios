// The bug report, as in the owner's PES 2018 app: a message, up to three pictures and the log go straight to the owner (ReportBody.swift says in what form). Opened from the launcher and from
// the gear in the game.
import SwiftUI
import UIKit
import PhotosUI
import ImageIO

private let reportService = URL(string: "https://pes18-stats.nanthawatcharoenpon-nc.workers.dev/crash")!

private enum Device {
    static let model: String = { var u = utsname(); uname(&u); return withUnsafeBytes(of: &u.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }()
    /// The build number the workflow wrote into the app; the game's version without one.
    static let build: String = {
        if let url = Bundle.main.resourceURL?.appendingPathComponent("dm/build.txt"), let n = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return "FIFA23-" + n }
        return "FIFA23"
    }()
}

private struct Shot: Identifiable { let id = UUID(); let image: UIImage; let jpeg: Data }

/// A picture as it is sent: at most 1280 points long and 250 KB. Made small at once, since the form may lie over the running game.
private func shot(_ data: Data) -> Shot? {
    let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1280] as CFDictionary
    guard let source = CGImageSourceCreateWithData(data as CFData, nil), let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
    let image = UIImage(cgImage: small)
    for quality in [0.8, 0.6, 0.45, 0.3, 0.15] { if let jpeg = image.jpegData(compressionQuality: quality), jpeg.count <= 250 * 1024 { return Shot(image: image, jpeg: jpeg) } }
    return nil
}

private struct ReportForm: View {
    let playing: Bool
    let close: () -> Void
    @State private var text = ""
    @State private var shots: [Shot] = []
    @State private var picked: [PhotosPickerItem] = []
    @State private var sending = false
    @State private var problem = ""
    @State private var sent: (id: Int, lost: Bool)?
    @FocusState private var writing: Bool

    private let navy = Color(red: 0.043, green: 0.039, blue: 0.29), mint = Color(red: 0.239, green: 0.969, blue: 0.706)
    private var note: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool { !sending && (!note.isEmpty || !shots.isEmpty) }

    var body: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea().onTapGesture { writing = false }
            Group { if let sent { thanks(sent.id, sent.lost) } else { form } }
                .padding(18).frame(maxWidth: 560)
                .background(Color(red: 0.075, green: 0.067, blue: 0.36), in: .rect(cornerRadius: 26))
                .padding(8)
        }
        .foregroundStyle(.white).tint(mint).environment(\.colorScheme, .dark)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            Task {
                for item in items where shots.count < ReportBody.pictures {
                    guard let data = try? await item.loadTransferable(type: Data.self), let s = await Task.detached(operation: { shot(data) }).value else { problem = "เปิดรูปไม่ได้ ลองรูปอื่น"; continue }
                    if shots.count < ReportBody.pictures { shots.append(s) }
                }
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "ladybug").foregroundStyle(mint)
                Text("แจ้งบัค").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: close) { Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 40, height: 40).contentShape(.rect) }
                    .buttonStyle(.plain).disabled(sending).accessibilityLabel("ปิด")
            }
            TextEditor(text: $text).focused($writing).scrollContentBackground(.hidden).disabled(sending)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .frame(minHeight: 44, maxHeight: 130)
                .background(Color.white.opacity(0.1), in: .rect(cornerRadius: 16))
                .overlay(alignment: .topLeading) {
                    if text.isEmpty { Text("เกิดอะไรขึ้น ตอนทำอะไรอยู่ เช่น ค้างตอนเข้าแมตช์").foregroundStyle(.white.opacity(0.45)).padding(.horizontal, 13).padding(.vertical, 12).allowsHitTesting(false) }
                }
            Text(problem.isEmpty ? "แนบ log ของเกม รุ่นเครื่อง และรุ่น iOS ไปให้ด้วย · แตะรูปเพื่อเอาออก" : problem)
                .font(.caption).foregroundStyle(problem.isEmpty ? .white.opacity(0.65) : Color(red: 1, green: 0.6, blue: 0.45)).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 8) {
                ForEach(shots) { s in
                    Button { shots.removeAll { $0.id == s.id } } label: { Image(uiImage: s.image).resizable().scaledToFill().frame(width: 64, height: 50).clipShape(.rect(cornerRadius: 14)).contentShape(.rect) }
                        .buttonStyle(.plain).disabled(sending).accessibilityLabel("เอารูปออก")
                }
                if shots.count < ReportBody.pictures {
                    PhotosPicker(selection: $picked, maxSelectionCount: ReportBody.pictures - shots.count, matching: .images) {
                        Label("แนบรูป", systemImage: "photo.badge.plus").font(.subheadline.weight(.medium)).lineLimit(1).fixedSize()
                            .padding(.horizontal, 14).frame(height: 50).background(Color.white.opacity(0.12), in: .rect(cornerRadius: 14))
                    }.buttonStyle(.plain).disabled(sending)
                }
                Spacer(minLength: 0)
                Button(action: send) {
                    Text(sending ? "กำลังส่ง…" : "ส่ง").font(.body.weight(.semibold)).foregroundStyle(navy).lineLimit(1).fixedSize()
                        .frame(minWidth: 110, minHeight: 46).background(mint, in: .capsule).contentShape(.capsule)
                }.buttonStyle(.plain).disabled(!ready).opacity(ready ? 1 : 0.45)
            }
        }
    }

    private func thanks(_ id: Int, _ lost: Bool) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(mint)
            Text("ส่งรายงานแล้ว ขอบคุณครับ").font(.title3.weight(.semibold))
            Text(verbatim: "เลขรายงาน #\(id) · แจ้งเลขนี้กับผู้พัฒนาได้").font(.subheadline).foregroundStyle(.white.opacity(0.75))
            if lost { Text("ข้อความกับ log ถึงแล้ว แต่รูปบางรูปส่งไม่ผ่าน").font(.subheadline).foregroundStyle(.white.opacity(0.75)) }
            Button(action: close) { Text("เสร็จ").font(.body.weight(.semibold)).foregroundStyle(navy).frame(minWidth: 130, minHeight: 46).background(mint, in: .capsule).contentShape(.capsule) }
                .buttonStyle(.plain).padding(.top, 4)
        }.frame(maxWidth: .infinity)
    }

    private func send() {
        guard ready else { return }
        guard note.count <= ReportBody.note else { problem = "ข้อความยาวเกินไป (\(note.count) จาก \(ReportBody.note) ตัว)"; return }
        writing = false; sending = true; problem = ""
        let note = note, jpegs = shots.map(\.jpeg), playing = playing, ios = UIDevice.current.systemVersion
        Task {
            let answer = await Task.detached(priority: .userInitiated) { () -> ReportBody.Answer in
                let log = ReportBody.log(in: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0], playing: playing)
                guard let body = try? ReportBody.json(device: ReportBody.device(), note: note, log: log, jpegs: jpegs, build: Device.build, model: Device.model, ios: ios) else { return .failed }
                var request = URLRequest(url: reportService, timeoutInterval: 60)
                request.httpMethod = "POST"; request.setValue("application/json", forHTTPHeaderField: "Content-Type"); request.httpBody = body
                return ReportBody.answer(try? await URLSession.shared.data(for: request).0)
            }.value
            sending = false
            switch answer {   // on a failure the message and the pictures stay, to try again
            case .sent(let id, let kept): sent = (id, kept < jpegs.count)
            case .slow: problem = "เพิ่งส่งไปเมื่อกี้ รอ 2 นาทีแล้วส่งใหม่ได้"
            case .failed: problem = "ส่งไม่สำเร็จ ตรวจสอบอินเทอร์เน็ตแล้วลองใหม่"
            }
        }
    }
}

/// Puts the form over what is on screen. playing: the game runs, so this run's log is the one to send.
func showReport(playing: Bool) {
    let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow)
    guard var top = window?.rootViewController else { return }
    while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
    var host: UIViewController?
    let h = UIHostingController(rootView: ReportForm(playing: playing) { host?.dismiss(animated: true); host = nil })
    h.view.backgroundColor = .clear; h.modalPresentationStyle = .overFullScreen; h.modalTransitionStyle = .crossDissolve
    host = h
    top.present(h, animated: true)
}
