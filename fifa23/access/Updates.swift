// The update check, as in the owner's PES 2018 app (runtime/ios/updater.mm): a small public list names the newest build. iOS does not let an app replace itself, so the player's signing app installs it:
// the launcher opens the download page or, when the list has a link to the IPA itself, fetches it and hands it over. Foundation and CryptoKit only: test.sh runs it on a Mac.
import Foundation
import CryptoKit

/// store/updates.json on the main branch (store/README.md).
struct UpdateList: Equatable {
    static let address = URL(string: "https://raw.githubusercontent.com/jamesmith97/fifa23ios/main/store/updates.json")!
    let build: Int, version, notes, sha256: String, page, ipa: URL?

    init?(_ data: Data) {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let build = o["latest_build"] as? Int, build > 0 else { return nil }
        func text(_ key: String) -> String { o[key] as? String ?? "" }
        func link(_ key: String) -> URL? { URL(string: text(key)).flatMap { $0.scheme?.lowercased() == "https" ? $0 : nil } }
        self.build = build; version = text("version"); notes = text("notes"); sha256 = text("ipa_sha256").lowercased(); page = link("url"); ipa = link("ipa_url")
    }

    static func load() async -> UpdateList? {
        let request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return UpdateList(data)
    }
}

enum IPAFile {
    static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Updates", isDirectory: true)
    static func place(_ build: Int) -> URL { folder.appendingPathComponent("FIFA23-\(build).ipa") }   // the number at the end tells the files apart
    static func clear() { try? FileManager.default.removeItem(at: folder) }

    /// An IPA is a zip file: a host that answers with a web page fails here even without a sum to compare.
    static func right(_ url: URL, sha256: String) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        var sum = SHA256(), first = true
        while let part = try? file.read(upToCount: 1 << 20), !part.isEmpty {
            if first { guard part.starts(with: [0x50, 0x4b, 3, 4]) else { return false }; first = false }
            sum.update(data: part)
        }
        return !first && (sha256.isEmpty || sum.finalize().map { String(format: "%02x", $0) }.joined() == sha256)
    }
}

/// Fetches one IPA; what a dropped connection left is used by the next try.
final class IPADownload: NSObject, URLSessionDownloadDelegate {
    enum End { case stored, wrong, failed }
    private let list: UpdateList, from: URL, progress: (Int64, Int64) -> Void, done: (End, Data?) -> Void
    private var session: URLSession?, task: URLSessionDownloadTask?, end = End.failed

    /// progress and done come on the main queue; done does not come after cancel().
    init(_ list: UpdateList, from: URL, resume: Data?, progress: @escaping (Int64, Int64) -> Void, done: @escaping (End, Data?) -> Void) {
        self.list = list; self.from = from; self.progress = progress; self.done = done
        super.init()
        let settings = URLSessionConfiguration.ephemeral; settings.timeoutIntervalForRequest = 45
        let session = URLSession(configuration: settings, delegate: self, delegateQueue: .main)
        self.session = session
        task = resume.map(session.downloadTask(withResumeData:)) ?? session.downloadTask(with: from)
        task?.resume()
    }
    private var cancelled = false
    func cancel() { cancelled = true; session?.invalidateAndCancel() }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten done: Int64, totalBytesExpectedToWrite all: Int64) { if !cancelled { progress(done, all) } }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {   // the file goes when this returns
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 || status == 206, IPAFile.right(location, sha256: list.sha256) else { end = .wrong; return }
        IPAFile.clear()
        do {
            try FileManager.default.createDirectory(at: IPAFile.folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: location, to: IPAFile.place(list.build)); end = .stored
        } catch { fputs("[RED] launcher: update: \(error.localizedDescription)\n", stderr) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        if !cancelled { done(end, (error as NSError?)?.userInfo[NSURLSessionDownloadTaskResumeData] as? Data) }
    }
}
