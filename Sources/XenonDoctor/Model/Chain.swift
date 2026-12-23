import Foundation
import AppKit

/// Green: fine. Grey: the last check got no answer, so nobody knows. Yellow: broken, and one
/// button fixes it. Red: broken, and only a person can fix it.
enum Severity: Int, Comparable {
    case fine = 0, unknown, fixable, needsYou

    static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }

    /// For dots and glyphs, where a bright yellow reads well.
    var color: NSColor {
        switch self {
        case .fine: return .systemGreen
        case .unknown: return .systemGray
        case .fixable: return .systemYellow
        case .needsYou: return .systemRed
        }
    }

    /// For words. System yellow vanishes on a light menu, so text gets an amber that
    /// keeps the same meaning and stays readable; dark menus keep the bright yellow.
    var textColor: NSColor {
        switch self {
        case .fine: return .systemGreen
        case .unknown: return .secondaryLabelColor
        case .needsYou: return .systemRed
        case .fixable:
            return NSColor(name: nil) { appearance in
                let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return dark ? .systemYellow : NSColor(srgbRed: 0.66, green: 0.45, blue: 0.0, alpha: 1)
            }
        }
    }

    /// How one row stands, as it is read aloud.
    var word: String {
        switch self {
        case .fine: return "fine"
        case .unknown: return "not known"
        case .fixable: return "a button fixes it"
        case .needsYou: return "needs you"
        }
    }
}

/// The links a game session depends on, in the order a person would check them: the
/// three shared ones, then one row per game.
enum Link: String, CaseIterable {
    case radio, pad, steam, game, factorio, undertale

    var title: String {
        switch self {
        case .radio: return "Bluetooth"
        case .pad: return "Controller"
        case .steam: return "Steam"
        case .game: return "Stardew Valley"
        case .factorio: return "Factorio"
        case .undertale: return "Undertale"
        }
    }

    var isGame: Bool { self == .game || self == .factorio || self == .undertale }

    /// The SF Symbol beside the row's title, tinted by the row's state.
    var symbol: String {
        switch self {
        case .radio: return "antenna.radiowaves.left.and.right"
        case .pad: return "gamecontroller.fill"
        case .steam: return "square.stack.3d.up.fill"
        case .game: return "leaf.fill"
        case .factorio: return "gearshape.2.fill"
        case .undertale: return "heart.fill"
        }
    }
}

/// A button the app can offer. Most repair something; the go-there ones open the one
/// place where the fix lives, because the app cannot do it for the person.
enum RepairKind: String, CaseIterable {
    case powerOnRadio, reconnectPad, restartBluetooth, restartSteam, applyPin, clearPadBlock
    case relaunchGame, relaunchFactorio, relaunchUndertale, enableFactorioPad
    case openBluetooth, addPad, openBluetoothPrivacy, openAccessibility, installSteam, installGame, installFactorio, installUndertale

    /// The same as a next step, for the line under the app's name.
    var step: String {
        switch self {
        case .powerOnRadio: return "turn Bluetooth on"
        case .reconnectPad: return "reconnect the pad"
        case .restartBluetooth: return "restart Bluetooth"
        case .restartSteam: return "restart Steam"
        case .applyPin: return "fix Steam's settings"
        case .clearPadBlock: return "clear the old block"
        case .relaunchGame, .relaunchFactorio, .relaunchUndertale: return "relaunch \(Game.forRelaunch(self)?.title ?? "the game")"
        case .enableFactorioPad: return "set up Factorio"
        case .openBluetooth: return "pair a pad"
        case .addPad: return "name the new pad"
        case .openBluetoothPrivacy: return "allow Bluetooth"
        case .openAccessibility: return "allow key presses"
        case .installSteam: return "get Steam"
        case .installGame, .installFactorio, .installUndertale: return "install \(Game.forInstall(self)?.title ?? "the game")"
        }
    }

    var title: String {
        switch self {
        case .powerOnRadio: return "Turn Bluetooth on"
        case .reconnectPad: return "Reconnect controller"
        case .restartBluetooth: return "Restart Bluetooth"
        case .restartSteam: return "Restart Steam"
        case .applyPin: return "Fix Steam settings"
        case .clearPadBlock: return "Clear the stale controller block"
        case .relaunchGame: return "Relaunch Stardew Valley"
        case .relaunchFactorio: return "Relaunch Factorio"
        case .relaunchUndertale: return "Relaunch Undertale"
        case .enableFactorioPad: return "Set up Factorio for the pad"
        case .openBluetooth: return "Open Bluetooth settings"
        case .addPad: return "Name it in Settings"
        case .openBluetoothPrivacy: return "Open Bluetooth privacy settings"
        case .openAccessibility: return "Allow Xenon Doctor to press keys"
        case .installSteam: return "Get Steam"
        case .installGame: return "Install Stardew Valley in Steam"
        case .installFactorio: return "Install Factorio in Steam"
        case .installUndertale: return "Install Undertale in Steam"
        }
    }

    /// Said beside the spinner while this repair runs, for the ones known to take long.
    /// Steam answers a quit with "cancel" and exits 20 to 40 seconds later (docs/process.md).
    var waitNote: String? {
        switch self {
        case .restartSteam: return "can take 40 s"
        default: return nil
        }
    }

    /// True for the buttons that open a window elsewhere and leave the person to finish.
    var goesThere: Bool {
        switch self {
        case .openBluetooth, .addPad, .openBluetoothPrivacy, .openAccessibility, .installSteam, .installGame, .installFactorio, .installUndertale: return true
        default: return false
        }
    }
}

/// A pad that is on, and its charge once it has said.
struct PadOn: Equatable {
    let mark: String
    var charge: Charge?
}

/// What one link looks like right now: fine, or broken with the one button that fixes it.
/// `hint` is the full sentence for a person, shown in the window. `brief` is its one-line
/// form for the menu; when a probe gives none, the menu shows the hint's first clause.
struct LinkState: Equatable {
    let link: Link
    let ok: Bool
    let detail: String
    let repair: RepairKind?
    let hint: String?
    let brief: String?
    /// Fine because nothing is happening (Steam or the game not running). Drawn as a
    /// faded green so a row that is merely dormant reads differently from one at work.
    let idle: Bool
    /// A game row for a game that is up, or that Steam still thinks is up. Only such a
    /// game gets a say in the menu bar.
    let inPlay: Bool
    /// The pads that are on, even while something else about them is wrong. Only the
    /// controller row has any.
    let pads: [PadOn]
    /// A stronger fix that touches more than this row, and what it does to the rest. Offered
    /// beside the first one, never run by it.
    struct Second: Equatable { let repair: RepairKind, note: String }
    let second: Second?
    /// The next step in a few words, where the button is not it.
    let step: String?
    /// Nobody knows: it was fine when last read, and the read since then got no answer.
    let unread: Bool

    init(_ link: Link, ok: Bool, detail: String, repair: RepairKind? = nil, hint: String? = nil, brief: String? = nil, idle: Bool = false, inPlay: Bool = false, pads: [PadOn] = [],
         second: Second? = nil, step: String? = nil, unread: Bool = false) {
        self.link = link
        self.ok = ok
        self.detail = detail
        self.repair = repair
        self.hint = hint
        self.brief = brief
        self.idle = idle
        self.inPlay = inPlay
        self.pads = pads
        self.second = second
        self.step = step
        self.unread = unread
    }

    var severity: Severity {
        if ok { return .fine }
        if unread { return .unknown }
        // Nothing waits on a game that is not up: it is something to set up, never an alarm.
        if link.isGame, !inPlay, repair != nil { return .fixable }
        return repair.map { !$0.goesThere } == true ? .fixable : .needsYou
    }

    /// What to do about it next.
    var next: String {
        step ?? (unread ? "waiting for \(link == .pad ? "the pad" : link.title)" : repair?.step ?? "needs you")
    }

    var dotColor: NSColor {
        ok && idle ? NSColor.systemGreen.withAlphaComponent(0.4) : severity.color
    }

    /// Two or three words for the menu bar when this link is the problem.
    var shortHint: String {
        switch link {
        case .radio: return "Bluetooth"
        case .pad: return repair == .openBluetooth ? "pair pad" : pads.isEmpty ? "pad off" : "pad"
        case .steam: return "Steam"
        case .game: return "Stardew"
        case .factorio: return "Factorio"
        case .undertale: return "Undertale"
        }
    }

    /// One line for the menu, capped so the menu never grows a paragraph.
    var menuHint: String? {
        if let b = brief { return b }
        guard let h = hint else { return nil }
        let firstClause = h.split(whereSeparator: { $0 == "." || $0 == ":" }).first.map(String.init) ?? h
        let trimmed = firstClause.trimmingCharacters(in: .whitespaces)
        return trimmed.count > 64 ? String(trimmed.prefix(61)) + "…" : trimmed
    }
}

struct ChainSnapshot {
    let links: [LinkState]
    let takenAt: Date

    var allOK: Bool { links.allSatisfy { $0.ok } }
    /// What to see to first: the worst of the links in use, and only when those are fine
    /// something about a game that is not up. So every surface leads with the same thing.
    var worst: LinkState? {
        [links.filter { !$0.link.isGame || $0.inPlay }, links].lazy.compactMap { part in part.max { $0.severity < $1.severity }.flatMap { $0.ok ? nil : $0 } }.first
    }
    var severity: Severity { worst?.severity ?? .fine }

    /// The line under the app's name: the next step, or that there is none.
    var headline: String { worst?.next ?? "all fine" }
    /// The same where a line starts with a capital.
    var title: String { headline.prefix(1).uppercased() + headline.dropFirst() }

    /// Every link fine and a game up: the one moment the app has nothing left to say.
    var playing: Bool { allOK && game != nil }
    /// The game that is up.
    var game: Link? { links.first { $0.link.isGame && $0.detail.hasPrefix("running") }?.link }
    static let playingLine = "Choppa da Wood (enjoy the game)"

    /// What the menu bar shows: every row that is not a game, plus the one game in play.
    /// Only one game is meant to run at a time; if two do, the first in `Game.all` wins,
    /// so the pick never flickers between refreshes. With no game up, no game row shows,
    /// and a closed game's setup warnings stay in the window.
    var menuBar: ChainSnapshot {
        let game = links.first { $0.link.isGame && $0.inPlay }?.link
        return ChainSnapshot(links: links.filter { !$0.link.isGame || $0.link == game }, takenAt: takenAt)
    }

    /// The row for one link, when the snapshot has it.
    func state(_ link: Link) -> LinkState? { links.first { $0.link == link } }

    /// One line per link, the shape `--status` prints.
    var text: String {
        links.map { s in
            let mark = s.ok ? "ok  " : "FIX "
            var line = "\(s.link.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)) \(mark) \(s.detail)"
            if let r = s.repair { line += "  [\(r.title)]" }
            if let more = s.second { line += "  [\(more.repair.title): \(more.note)]" }
            if let h = s.hint { line += "\n       \(h)" }
            return line
        }.joined(separator: "\n")
    }
}

protocol Probe {
    var link: Link { get }
    func read() -> LinkState
}

protocol Repair {
    var kind: RepairKind { get }
    /// Runs the fix and returns the link state it produced, so the menu repaints from the same type.
    func run() -> LinkState
}

/// Runs every probe in order and hands back one snapshot.
struct Chain {
    let probes: [Probe]

    static func standard() -> Chain {
        Chain(probes: [RadioProbe(), PadProbe(), SteamProbe()] + Game.all.map { GameProbe(game: $0) })
    }

    /// Probes that are still running from an earlier snapshot. A system call that never
    /// returns (seen: the Bluetooth power-state query, four threads deep) must not stall
    /// the rows or spawn a new stuck thread every five seconds.
    private static var inFlight = Set<Link>()
    private static var lastRead = [Link: (state: LinkState, at: Date)]()
    /// Probes that ran out of time and have not come back, so each is logged once.
    private static var silent = Set<Link>()
    private static let lock = NSLock()
    static let probeTimeout: TimeInterval = 6

    /// `fresh` waits for any probe still running from an earlier cycle, so every row in
    /// the result is a new reading. Used after a repair; the timer's cycles do not wait.
    /// `onRow` hears each row as its probe answers, on the probe's thread, so a first load
    /// can fill in row by row instead of waiting for the slowest one.
    func snapshot(fresh: Bool = false, onRow: ((LinkState) -> Void)? = nil) -> ChainSnapshot {
        if ProcessInfo.processInfo.environment["XENON_DEMO"] == "playing" { return Chain.demoPlaying }
        Pads.follow()
        if fresh {
            let deadline = Date().addingTimeInterval(Chain.probeTimeout)
            while Date() < deadline {
                Chain.lock.lock()
                let busy = !Chain.inFlight.isEmpty
                Chain.lock.unlock()
                if !busy { break }
                Thread.sleep(forTimeInterval: 0.2)
            }
        }
        let group = DispatchGroup()
        var fresh = [Link: LinkState]()
        for p in probes {
            Chain.lock.lock()
            let busy = Chain.inFlight.contains(p.link)
            if !busy { Chain.inFlight.insert(p.link) }
            Chain.lock.unlock()
            if busy { continue }
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let s = p.read()
                Chain.lock.lock()
                fresh[s.link] = s
                Chain.lastRead[s.link] = (s, Date())
                Chain.inFlight.remove(s.link)
                Chain.lock.unlock()
                onRow?(s)
                group.leave()
            }
        }
        _ = group.wait(timeout: .now() + Chain.probeTimeout)
        Chain.lock.lock()
        let out = Chain.inFlight.intersection(probes.map(\.link).filter { fresh[$0] == nil })
        for link in out.subtracting(Chain.silent) { Trace.faults.error("\(link.rawValue, privacy: .public) has not answered for \(Chain.probeTimeout, privacy: .public) s") }
        for link in Chain.silent.subtracting(out) { Trace.faults.notice("\(link.rawValue, privacy: .public) answers again") }
        Chain.silent = out
        let links = Link.allCases.map { link in
            fresh[link] ?? Chain.lastRead[link].map { Chain.stale($0.state, readAt: $0.at) } ?? Chain.notAnswering(link)
        }
        Chain.lock.unlock()
        return ChainSnapshot(links: links, takenAt: Date())
    }

    /// The row shown while a probe has not come back: what the person can do about it.
    static func notAnswering(_ link: Link) -> LinkState {
        switch link {
        case .radio:
            return LinkState(.radio, ok: false, detail: "not answering",
                             hint: "macOS's Bluetooth service is not replying. Turn Bluetooth off and on from the menu bar; if that does not help, restart the Mac.",
                             brief: "Turn Bluetooth off and on from the menu bar", step: "restart Bluetooth")
        case .pad:
            return LinkState(.pad, ok: false, detail: "not answering",
                             hint: "The Bluetooth device list is not replying. Turn Bluetooth off and on from the menu bar.",
                             brief: "Turn Bluetooth off and on from the menu bar", step: "restart Bluetooth")
        default:
            return LinkState(link, ok: false, detail: "not answering", hint: "The check is taking too long; it retries on its own.", brief: "Retrying", unread: true)
        }
    }

    /// A previous answer carried forward while the current read gets none. What was fine
    /// then may not be now, so it is not called fine. A pad may have gone since: its old
    /// charge is dropped, and which pads are on is asked again, because that answer never
    /// waits for Bluetooth.
    static func stale(_ s: LinkState, readAt: Date = Date()) -> LinkState {
        LinkState(s.link, ok: false, detail: Charge.without(s.detail) + " (last read \(readAt.formatted(date: .omitted, time: .shortened)))",
                  repair: s.repair, hint: s.hint, brief: s.brief, idle: s.idle, inPlay: s.inPlay,
                  pads: s.link == .pad ? PadProbe.on(PadBattery.shared.attachedPads()) : [], second: s.second, step: s.step, unread: s.ok || s.unread)
    }

    /// Screenshot fixtures: one row the app can fix, and one only a person can.
    static let demoFixable = ChainSnapshot(links: [
        LinkState(.radio, ok: true, detail: "on"),
        LinkState(.pad, ok: false, detail: "SQUARE paired, not connected", repair: .reconnectPad,
                  hint: "Press PS once. If it blinks, connects, then drops: Hold Share and PS together until the light bar blinks fast, then let go.",
                  brief: "Press PS. Blinks then drops? Hold Share + PS until it blinks fast", step: "press PS on SQUARE"),
        LinkState(.steam, ok: true, detail: "not running (starts with the game)", idle: true),
        LinkState(.game, ok: true, detail: "not running", idle: true),
        LinkState(.factorio, ok: true, detail: "not running", idle: true),
        LinkState(.undertale, ok: true, detail: "not running", idle: true),
    ], takenAt: Date().addingTimeInterval(-40))

    /// The same after a try that no pad answered, with other things on Bluetooth.
    static let demoHeldBack = ChainSnapshot(links: demoFixable.links.map { s in
        guard s.link == .pad else { return s }
        return LinkState(.pad, ok: false, detail: s.detail, repair: s.repair, hint: s.hint, brief: s.brief,
                         second: .init(repair: .restartBluetooth, note: OtherDevices.cost(["Magic Mouse", "Magic Keyboard", "AirPods Pro"])), step: s.step)
    }, takenAt: Date())

    static let demoNeedsYou = ChainSnapshot(links: [
        notAnswering(.radio),
        PadProbe.nonePaired(listed: true),
        LinkState(.steam, ok: true, detail: "running, Steam Input off for the games"),
        LinkState(.game, ok: true, detail: "not running", idle: true),
        LinkState(.factorio, ok: true, detail: "not running", idle: true),
        LinkState(.undertale, ok: true, detail: "not running", idle: true),
    ], takenAt: Date().addingTimeInterval(-300))

    /// A pad nearly flat, and a game with something to set up.
    static let demoLow = ChainSnapshot(links: [
        LinkState(.radio, ok: true, detail: "on"),
        LinkState(.pad, ok: true, detail: "CIRCLE connected, battery 15%", pads: [PadOn(mark: "CIRCLE", charge: Charge(percent: 15, charging: false))]),
        LinkState(.steam, ok: true, detail: "not running (starts with the game)", idle: true),
        LinkState(.game, ok: true, detail: "not running", idle: true),
        LinkState(.factorio, ok: false, detail: "set to keyboard and mouse input", repair: .enableFactorioPad,
                  hint: "Factorio only listens to a pad when its input method is set to game controller. One click sets it, and binds copy, paste, search and undo to the pad.",
                  brief: "Input method is keyboard; the button sets it"),
        LinkState(.undertale, ok: false, detail: "pad cannot press its keys yet", repair: .openAccessibility,
                  hint: "Undertale cannot read a pad on a Mac, so Xenon Doctor presses keys for it. Turn on Xenon Doctor in the Accessibility list, then come back.",
                  brief: "Switch Xenon Doctor on in the Accessibility list"),
    ], takenAt: Date().addingTimeInterval(-20))

    /// A screenshot aid: the all-green, game-running picture without launching a game.
    static let demoPlaying = ChainSnapshot(links: [
        LinkState(.radio, ok: true, detail: "on"),
        LinkState(.pad, ok: true, detail: "SQUARE connected, battery 85%", pads: [PadOn(mark: "SQUARE", charge: Charge(percent: 85, charging: false))]),
        LinkState(.steam, ok: true, detail: "running, Steam Input off for the games"),
        LinkState(.game, ok: true, detail: "running", inPlay: true),
        LinkState(.factorio, ok: true, detail: "not running", idle: true),
        LinkState(.undertale, ok: true, detail: "not running", idle: true),
    ], takenAt: Date())
}
