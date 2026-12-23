import AppKit
import ClaudeMacKit
import SwiftUI

/// The owner's choices from Settings: how the app looks, how big its text is, which
/// releases it updates to, and the panel's keyboard shortcuts. One shared copy, kept in
/// UserDefaults, that every surface reads and redraws from.
final class Prefs: ObservableObject {
    static let shared = Prefs()

    enum Look: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    enum Channel: String, CaseIterable, Identifiable {
        case stable, beta
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    /// A place the panel opens, whose ⌘ shortcut the owner can change. The standard keys are
    /// fixed and listed separately in Settings.
    enum Action: String, CaseIterable, Identifiable {
        case open, tester, map, guide
        var id: String { rawValue }
        var title: String {
            switch self {
            case .open: return "Status"
            case .tester: return "Button tester"
            case .map: return "Controller map"
            case .guide: return "Controller guide"
            }
        }
        /// The one word under its icon in the panel.
        var word: String {
            switch self {
            case .open: return "Status"
            case .tester: return "Test"
            case .map: return "Map"
            case .guide: return "Guide"
            }
        }
        /// The same icon as the tab it opens.
        var symbol: String {
            switch self {
            case .open: return DoctorWindow.Tab.status.page.symbol
            case .tester: return DoctorWindow.Tab.tester.page.symbol
            case .map: return DoctorWindow.Tab.map.page.symbol
            case .guide: return DoctorWindow.Tab.guide.page.symbol
            }
        }
        var defaultKey: String {
            switch self {
            case .open: return "o"
            case .tester: return "t"
            case .map: return "m"
            case .guide: return "g"
            }
        }
    }

    /// Keys that already mean something everywhere, so they cannot be given to an action:
    /// the standard ones, search, the text size, and a digit for each tab.
    static let reservedKeys: Set<String> = ["q", "w", ",", "h", "f", "0", "1", "2", "3", "4", "5", "6"]

    private let defaults = UserDefaults.standard
    /// Off while pictures are drawn at every size, so the person's own choice is left alone.
    static var keeps = true

    @Published var look: Look { didSet { defaults.set(look.rawValue, forKey: "look"); applyLook() } }
    @Published var textSize: SettingsKit.Size { didSet { if Prefs.keeps { defaults.set(textSize.rawValue, forKey: "textSize") } } }
    @Published var channel: Channel { didSet { defaults.set(channel.rawValue, forKey: "updateChannel") } }
    @Published private(set) var keys: [Action: String]

    private init() {
        look = Look(rawValue: defaults.string(forKey: "look") ?? "") ?? .system
        textSize = SettingsKit.Size(rawValue: defaults.string(forKey: "textSize") ?? "") ?? .medium
        channel = Channel(rawValue: defaults.string(forKey: "updateChannel") ?? "") ?? .stable
        var k: [Action: String] = [:]
        for a in Action.allCases {
            // A key chosen before it was reserved goes back to the default.
            k[a] = defaults.string(forKey: "key.\(a.rawValue)").flatMap { Prefs.reservedKeys.contains($0) ? nil : $0 } ?? a.defaultKey
        }
        keys = k
    }

    func key(_ a: Action) -> String { keys[a] ?? a.defaultKey }

    /// Sets one shortcut. Returns the reason it was refused, or nil when it was saved.
    @discardableResult
    func setKey(_ a: Action, _ raw: String) -> String? {
        let k = raw.lowercased().trimmingCharacters(in: .whitespaces)
        if let why = Prefs.refusal(for: k, action: a, current: keys) { return why }
        keys[a] = k
        defaults.set(k, forKey: "key.\(a.rawValue)")
        return nil
    }

    func resetKeys() {
        for a in Action.allCases { defaults.removeObject(forKey: "key.\(a.rawValue)"); keys[a] = a.defaultKey }
    }

    /// Why a key cannot be used for an action, or nil when it can. Kept pure for the self-test.
    static func refusal(for k: String, action: Action, current: [Action: String]) -> String? {
        guard k.count == 1, let c = k.first, c.isLetter || c.isNumber else { return "One letter or digit" }
        if reservedKeys.contains(k) { return "⌘\(k.uppercased()) has a fixed use" }
        if let other = current.first(where: { $0.key != action && $0.value == k })?.key {
            return "⌘\(k.uppercased()) opens \(other.title)"
        }
        return nil
    }

    /// The action a ⌘ press in the panel asks for, if any.
    func action(forKey k: String) -> Action? {
        keys.first { $0.value == k.lowercased() }?.key
    }

    /// Applies the appearance to the whole app. A launch flag (`--light`, `--dark`) wins
    /// for that run, so screenshots of both themes stay possible.
    var launchOverride: NSAppearance?
    func applyLook() {
        if let o = launchOverride { NSApp?.appearance = o; return }
        switch look {
        case .system: NSApp?.appearance = nil
        case .light: NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    /// A font size scaled by the chosen text size.
    func size(_ base: CGFloat) -> CGFloat { (base * textSize.text()).rounded() }
}

/// "just now", "12s ago", "4m ago", "2h ago", "3d ago": how long ago, for rows where recency
/// matters. The absolute time goes in the tooltip beside it.
enum Ago {
    static func text(_ date: Date, now: Date = Date()) -> String {
        let s = Int(now.timeIntervalSince(date))
        if s < 5 { return "just now" }
        if s < 60 { return "\(s)s ago" }
        if s < 3600 { return "\(s / 60)m ago" }
        if s < 86400 { return "\(s / 3600)h ago" }
        return "\(s / 86400)d ago"
    }

    static func absolute(_ date: Date) -> String {
        DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .medium)
    }
}
