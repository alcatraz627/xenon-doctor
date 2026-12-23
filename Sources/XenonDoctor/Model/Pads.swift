import Foundation

/// One pad in the registry: the pencil mark on its back and its Bluetooth address.
struct KnownPad: Codable, Equatable {
    let mark: String
    let mac: String
    var note: String?

    /// IOBluetooth writes addresses as lowercase with dashes; System Settings shows
    /// uppercase with colons. Compare on the bare hex.
    var bareMAC: String { KnownPad.bare(mac) }

    static func bare(_ s: String) -> String {
        s.lowercased().filter { $0.isHexDigit }
    }

    /// Bare hex as System Settings writes an address.
    static func colons(_ bare: String) -> String {
        stride(from: 0, to: bare.count, by: 2).map { String(bare.dropFirst($0).prefix(2)) }.joined(separator: ":").uppercased()
    }
}

/// The pad model the app is for and the household's pads of that model. This is the
/// whole file the app reads; edit it, or use `--add-pad`, to bring a third pad in.
struct PadRegistry: Codable, Equatable {
    var model: String
    var vendorID: String
    var productID: String
    var pads: [KnownPad]

    static let builtIn = PadRegistry(
        model: "Cosmic Byte Stratos Xenon (reports as a DualShock 4)",
        vendorID: "0x054C",
        productID: "0x09CC",
        pads: [
            KnownPad(mark: "SQUARE", mac: "D0:27:96:F5:49:AD", note: "Aakarsh's pad"),
            KnownPad(mark: "CIRCLE", mac: "D0:27:96:D0:11:6D", note: "Anmol's pad"),
        ]
    )

    /// Two pads that are nobody's, for pictures and measuring. The addresses are from the
    /// range set aside for examples.
    static let madeUp = PadRegistry(
        model: builtIn.model, vendorID: builtIn.vendorID, productID: builtIn.productID,
        pads: [
            KnownPad(mark: "SQUARE", mac: "00:00:5E:00:53:01", note: "First pad"),
            KnownPad(mark: "CIRCLE", mac: "00:00:5E:00:53:02", note: "Second pad"),
        ]
    )

    static func decode(_ data: Data) throws -> PadRegistry {
        try JSONDecoder().decode(PadRegistry.self, from: data)
    }

    func encoded() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(self)
    }
}

/// Where the registry comes from, first match wins: the user's file in Application
/// Support, then the copy inside the app bundle, then the built-in list. The user's file
/// is what `--add-pad` writes, so an added pad survives an app update.
enum Pads {
    static let userFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/XenonDoctor/pads.json")

    static var bundledFile: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("pads.json")
    }

    /// Read from many threads: the probes, the pad's reports and the windows.
    private static let lock = NSLock()
    private static var cached: (PadRegistry, String)?
    /// When the user's file last changed, as it was when it was read.
    private static var stamp: Date?
    private static func fileDate() -> Date? { (try? FileManager.default.attributesOfItem(atPath: userFile.path))?[.modificationDate] as? Date }

    /// The registry and a word for where it was read from.
    static func load() -> (registry: PadRegistry, source: String) {
        lock.lock(); defer { lock.unlock() }
        if let c = cached { return c }
        stamp = fileDate()
        let out: (PadRegistry, String)
        if let data = try? Data(contentsOf: userFile), let r = try? PadRegistry.decode(data) {
            out = (r, userFile.path)
        } else if let url = bundledFile, let data = try? Data(contentsOf: url), let r = try? PadRegistry.decode(data) {
            out = (r, "app bundle")
        } else {
            out = (.builtIn, "built in")
        }
        cached = out
        return out
    }

    static func reload() { lock.lock(); cached = nil; lock.unlock(); tell() }

    /// Posted on the main thread when the list may be another one.
    static let changed = Notification.Name("XenonDoctor.padListChanged")
    private static func tell() { DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) } }

    /// Reads the list again when the file has changed since, by `--add-pad` or by hand.
    static func follow() {
        lock.lock(); defer { lock.unlock() }
        if let c = cached, c.1 != "made up", fileDate() != stamp { cached = nil; tell() }
    }

    /// Uses the made-up pads until this run ends, whatever the household's list says or lacks.
    static func standIn() { lock.lock(); cached = (.madeUp, "made up"); lock.unlock() }

    static var registry: PadRegistry { load().registry }
    static var known: [KnownPad] { registry.pads }

    static var vendorID: Int { Int(registry.vendorID.dropFirst(2), radix: 16) ?? 0x054C }
    static var productID: Int { Int(registry.productID.dropFirst(2), radix: 16) ?? 0x09CC }
    /// SDL's ignore-list syntax for the pad, the value Steam's environment must carry.
    static var sdlIgnoreValue: String { "\(registry.vendorID.lowercased())/\(registry.productID.lowercased())" }

    static func pad(forMAC mac: String) -> KnownPad? {
        let b = KnownPad.bare(mac)
        return known.first { $0.bareMAC == b }
    }

    enum RegistryError: Error, CustomStringConvertible {
        case badMAC(String), badMark, duplicate(String), notFound(String)
        var description: String {
            switch self {
            case .badMark: return "a mark is one short word, up to 12 letters or digits"
            case .badMAC(let m): return "\(m) is not a Bluetooth address (six pairs of hex, like D0:27:96:F5:49:AD)"
            case .duplicate(let m): return "a pad with that mark or address already exists: \(m)"
            case .notFound(let m): return "no pad marked \(m)"
            }
        }
        /// The same for a line under the field.
        var words: String {
            switch self {
            case .badMark: return "One short word"
            case .duplicate(let m): return "\(m) is taken"
            default: return description
            }
        }
    }

    /// A mark as the rows write it, or nil when it is not one.
    static func mark(_ typed: String) -> String? {
        let m = typed.trimmingCharacters(in: .whitespaces).uppercased()
        return (1...12).contains(m.count) && m.allSatisfy { $0.isLetter || $0.isNumber } ? m : nil
    }

    /// Adds a pad and writes the user's file. The mark is uppercased so rows read alike.
    static func add(mark: String, mac: String, note: String?) throws {
        let bare = KnownPad.bare(mac)
        guard bare.count == 12 else { throw RegistryError.badMAC(mac) }
        guard let m = Pads.mark(mark) else { throw RegistryError.badMark }
        var r = registry
        if r.pads.contains(where: { $0.mark == m || $0.bareMAC == bare }) { throw RegistryError.duplicate(m) }
        r.pads.append(KnownPad(mark: m, mac: KnownPad.colons(bare), note: note))
        try save(r)
    }

    static func remove(mark: String) throws {
        var r = registry
        let m = mark.uppercased()
        guard r.pads.contains(where: { $0.mark == m }) else { throw RegistryError.notFound(m) }
        r.pads.removeAll { $0.mark == m }
        try save(r)
    }

    static func save(_ r: PadRegistry) throws {
        try FileManager.default.createDirectory(at: userFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try r.encoded().write(to: userFile, options: .atomic)
        reload()
    }

    /// The registry as text, the shape `--pads` prints.
    static func describe() -> String {
        let (r, source) = load()
        var lines = ["\(r.model)", "vendor \(r.vendorID) product \(r.productID), Steam ignore list \(sdlIgnoreValue)", "read from: \(source)", ""]
        for p in r.pads {
            lines.append("\(p.mark.padding(toLength: 8, withPad: " ", startingAt: 0)) \(p.mac)  \(p.note ?? "")")
        }
        lines.append("")
        lines.append("add one:    XenonDoctor --add-pad MARK D0:27:96:xx:xx:xx \"whose pad\"")
        lines.append("remove one: XenonDoctor --remove-pad MARK")
        lines.append("file:       \(userFile.path)")
        return lines.joined(separator: "\n")
    }
}
