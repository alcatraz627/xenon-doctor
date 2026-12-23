import Foundation
import AppKit

/// Keeps the app current from the GitHub releases of alcatraz627/xenon-doctor. Checks once
/// a day; when a newer tag exists the menu grows one row, and that
/// row downloads the zip, swaps the app bundle in place, and relaunches. A file the app
/// downloads itself carries no quarantine flag, so the new copy opens without the
/// right-click dance the first install needed.
final class Updater {
    struct Release: Equatable, Codable {
        let tag: String
        let version: String
        let zipURL: URL
    }

    enum State: Equatable {
        case idle, checking, upToDate, downloading
        case available(Release)
        /// A check or an install that did not work, as a line to show.
        case failed(String)
    }

    /// The last time GitHub answered, and what it had for the channel asked about.
    struct Answer: Codable {
        let at: Date, channel: String
        let newest: Release
    }

    static let repo = "alcatraz627/xenon-doctor"
    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    private(set) var state: State = .idle {
        didSet { onChange?() }
    }
    var onChange: (() -> Void)?
    private var timer: Timer?, retry: Timer?
    /// Counts the checks, so an answer that a later check has overtaken is dropped.
    private var asked = 0
    static let dailyHour = 15

    typealias Ask = (URLRequest, @escaping (Data?, URLResponse?, Error?) -> Void) -> Void
    /// Where the last answer is kept, the channel in force and the way to GitHub. The self-test gives its own.
    private let load: () -> Data?, save: (Data) -> Void, channel: () -> Prefs.Channel, ask: Ask

    init(load: @escaping () -> Data? = { UserDefaults.standard.data(forKey: "lastUpdateAnswer") },
         save: @escaping (Data) -> Void = { UserDefaults.standard.set($0, forKey: "lastUpdateAnswer") },
         channel: @escaping () -> Prefs.Channel = { Prefs.shared.channel },
         ask: @escaping Ask = { URLSession.shared.dataTask(with: $0, completionHandler: $1).resume() }) {
        (self.load, self.save, self.channel, self.ask) = (load, save, channel, ask)
    }

    private var answer: Answer? { load().flatMap { try? JSONDecoder().decode(Answer.self, from: $0) } }
    /// When GitHub last answered, for the Updates page. A check that failed does not count.
    var lastCheck: Date? { answer?.at }

    /// One check a day, at three in the afternoon. At launch, only when the last answer is
    /// nearly a day old or was for the other channel; otherwise that answer still stands.
    func startPolling() {
        if let a = answer, a.channel == channel().rawValue, Date().timeIntervalSince(a.at) < 20 * 3600 {
            state = Updater.isNewer(a.newest.version, than: Updater.currentVersion) ? .available(a.newest) : .upToDate
        } else {
            check()
        }
        scheduleDaily()
    }

    /// The other channel was picked: what was on offer is withdrawn and GitHub is asked again.
    func channelChanged() {
        guard state != .downloading else { return }   // the install looks at the channel itself
        state = .idle
        check()
    }

    static func nextDaily(after now: Date = Date()) -> Date {
        var cal = Calendar.current
        cal.timeZone = .current
        var parts = cal.dateComponents([.year, .month, .day], from: now)
        parts.hour = dailyHour
        parts.minute = 0
        parts.second = 0
        let today = cal.date(from: parts)!
        return today > now ? today : cal.date(byAdding: .day, value: 1, to: today)!
    }

    private func scheduleDaily() {
        timer?.invalidate()
        let fire = Updater.nextDaily()
        let t = Timer(fire: fire, interval: 24 * 3600, repeats: true) { [weak self] _ in self?.check() }
        t.tolerance = 600
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Asks GitHub for the latest release. `force` is the menu's explicit ask and skips
    /// nothing; the scheduled path is already rate-limited by its timer.
    func check(force: Bool = false, completion: ((State) -> Void)? = nil) {
        if case .downloading = state { completion?(state); return }
        state = .checking
        asked += 1
        let mine = asked, channel = channel()
        // Stable asks for the latest full release. Beta reads the recent list, where
        // pre-releases appear too, and takes the newest version in it.
        let beta = channel == .beta
        let path = beta ? "releases?per_page=15" : "releases/latest"
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Updater.repo)/\(path)")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("XenonDoctor/\(Updater.currentVersion)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 20
        ask(req) { [weak self] data, response, error in
            let next: State
            var kept: Data?
            if let error = error {
                next = .failed("Check failed: \(error.localizedDescription)")
            } else if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                next = .failed("Check failed: GitHub answered \(http.statusCode)")
            } else if let data = data, let rel = beta ? Updater.newest(inList: data) : Updater.parse(data) {
                next = Updater.isNewer(rel.version, than: Updater.currentVersion) ? .available(rel) : .upToDate
                kept = try? JSONEncoder().encode(Answer(at: Date(), channel: channel.rawValue, newest: rel))
            } else {
                next = .failed("Check failed: could not read the release list")
            }
            DispatchQueue.main.async {
                guard let self, self.asked == mine else { completion?(next); return }
                if let kept { self.save(kept) }
                self.tryAgainLater(kept == nil)
                self.state = next
                completion?(next)
            }
        }
    }

    /// A failed check is made again in an hour, until one is answered.
    private func tryAgainLater(_ again: Bool) {
        retry?.invalidate()
        retry = nil
        guard again else { return }
        let t = Timer(timeInterval: 3600, repeats: false) { [weak self] _ in self?.check() }
        t.tolerance = 600
        RunLoop.main.add(t, forMode: .common)
        retry = t
    }

    static func parse(_ data: Data) -> Release? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return release(from: obj)
    }

    /// The newest release with a zip in a GitHub release list, pre-releases included,
    /// drafts left out.
    static func newest(inList data: Data) -> Release? {
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        let releases = list.filter { ($0["draft"] as? Bool) != true }.compactMap(release(from:))
        return releases.max { isNewer($1.version, than: $0.version) }
    }

    private static func release(from obj: [String: Any]) -> Release? {
        guard let tag = obj["tag_name"] as? String,
              let assets = obj["assets"] as? [[String: Any]] else { return nil }
        let zip = assets.first { ($0["name"] as? String)?.hasSuffix(".zip") == true }
        guard let urlString = zip?["browser_download_url"] as? String, let url = URL(string: urlString) else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return Release(tag: tag, version: version, zipURL: url)
    }

    /// Dotted numeric compare: 0.10.0 is newer than 0.9.1; a missing part counts as zero.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0.filter { $0.isNumber }) ?? 0 }
        let b = current.split(separator: ".").map { Int($0.filter { $0.isNumber }) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// The bundle to replace: the running app when it is a real .app, else Applications.
    static func installTarget() -> URL {
        let bundle = Bundle.main.bundleURL
        if bundle.pathExtension == "app" { return bundle }
        return URL(fileURLWithPath: "/Applications/XenonDoctor.app")
    }

    func installAvailable() {
        guard case .available(let rel) = state else { return }
        let wanted = channel()
        install(rel, still: { [weak self] in self?.channel() == wanted }) { [weak self] result in
            if case .success(let target) = result { Updater.relaunch(target) } else if self?.channel() != wanted { self?.check() }
        }
    }

    /// Downloads the zip, unpacks it beside the target, swaps the bundles, and reports the
    /// new bundle's path. The old bundle is kept in the temp folder until the next reboot.
    /// `still` is asked on the main thread before the swap: false when it is no longer wanted.
    func install(_ rel: Release, still: @escaping () -> Bool = { true }, completion: @escaping (Result<URL, Error>) -> Void) {
        state = .downloading
        let task = URLSession.shared.downloadTask(with: rel.zipURL) { [weak self] tmp, response, error in
            let result: Result<URL, Error>
            do {
                if let error = error { throw error }
                guard let tmp = tmp else { throw UpdateError.message("no file arrived") }
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    throw UpdateError.message("download answered \(http.statusCode)")
                }
                guard DispatchQueue.main.sync(execute: still) else { throw UpdateError.message("the channel changed") }
                result = .success(try Updater.swapIn(zipAt: tmp, version: rel.version))
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                switch result {
                case .success: self?.state = .upToDate
                case .failure(let e): self?.state = .failed("Update failed: \((e as? UpdateError)?.description ?? e.localizedDescription)")
                }
                completion(result)
            }
        }
        task.resume()
    }

    enum UpdateError: Error, CustomStringConvertible {
        case message(String)
        var description: String {
            switch self { case .message(let m): return m }
        }
    }

    private static func swapIn(zipAt tmp: URL, version: String) throws -> URL {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("xenondoctor-update-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        let zip = work.appendingPathComponent("XenonDoctor-\(version).zip")
        try fm.moveItem(at: tmp, to: zip)
        let (status, out) = Shell.run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path], limit: 120)
        guard status == 0 else { throw UpdateError.message("could not unpack: \(out)") }
        guard let newApp = try fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)
                .first(where: { $0.pathExtension == "app" }) else {
            throw UpdateError.message("the zip held no app")
        }
        _ = Shell.run("/usr/bin/xattr", ["-cr", newApp.path])
        let target = installTarget()
        let parent = target.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: parent.path) else {
            throw UpdateError.message("cannot write to \(parent.path)")
        }
        if fm.fileExists(atPath: target.path) {
            let old = work.appendingPathComponent("XenonDoctor-old.app")
            try fm.moveItem(at: target, to: old)
        }
        try fm.moveItem(at: newApp, to: target)
        return target
    }

    /// Starts the new copy, then quits this one. `open -n` forces a fresh instance even
    /// though the bundle id matches the process that is still running.
    static func relaunch(_ target: URL) {
        Shell.run("/usr/bin/open", ["-n", target.path])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            NSApp?.terminate(nil)
            exit(0)
        }
    }
}
