import Foundation

/// An answer worked out from a file, kept until that file changes.
///
/// The rows are read every five seconds while someone looks, and most of what they read
/// (Steam's logs and settings, Factorio's config) has not changed since the last time.
/// The file's size, date and number on disk are checked on every read, so a change by
/// Steam or a game is seen on the very next one. A link is followed to the file it names.
final class FileAnswer<Answer> {
    private struct Stamp: Equatable { let size: Int, changed: Date, inode: UInt64 }
    private let lock = NSLock()
    private var kept: [String: (stamp: Stamp, answer: Answer)] = [:]
    /// How often a file was really read, for the self-test.
    private(set) var reads = 0

    /// `work` gets the file's text. Nil when the file cannot be read. `name` keeps apart
    /// two questions asked of the same file.
    func answer(_ url: URL, _ name: String = "", work: (String) -> Answer) -> Answer? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path) else { return nil }
        let stamp = Stamp(size: (a[.size] as? Int) ?? -1, changed: (a[.modificationDate] as? Date) ?? .distantPast,
                          inode: (a[.systemFileNumber] as? UInt64) ?? 0)
        let key = url.path + "\u{0}" + name
        lock.lock()
        if let k = kept[key], k.stamp == stamp { lock.unlock(); return k.answer }
        reads += 1
        lock.unlock()
        // The text and what the parser makes of it are let go here, not at the next idle moment.
        return autoreleasepool {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            let out = work(text)
            lock.lock()
            kept[key] = (stamp, out)
            lock.unlock()
            return out
        }
    }
}
