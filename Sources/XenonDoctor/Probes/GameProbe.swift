import Foundation
import AppKit

/// Is this game installed and running, and can the pad reach it through the path this
/// game uses. Steam's own idea of "running" can outlive the game window, which is the
/// state the owner was in when he reached for Stop; that case gets the gentle relaunch.
struct GameProbe: Probe {
    let game: Game
    var link: Link { game.link }

    static func runningGame(_ game: Game) -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == game.bundleID }
    }

    /// Steam writes one manifest per installed game into each library folder it knows.
    static func installed(_ game: Game) -> Bool {
        let name = "appmanifest_\(game.steamAppID).acf"
        var libraries = [SteamPaths.root.appendingPathComponent("steamapps")]
        let listing = SteamPaths.root.appendingPathComponent("steamapps/libraryfolders.vdf")
        libraries += folders.answer(listing) { text in
            let entries = (try? KeyValues.parse(text))?.child("libraryfolders")?.children ?? []
            return entries.compactMap { $0.get(path: ["path"]) }.map { URL(fileURLWithPath: $0).appendingPathComponent("steamapps") }
        } ?? []
        return libraries.contains { FileManager.default.fileExists(atPath: $0.appendingPathComponent(name).path) }
    }

    /// Steam lists the game as running in its process log until it sees the exit.
    static func steamThinksRunning(_ game: Game) -> Bool {
        let log = SteamPaths.logs.appendingPathComponent("gameprocess_log.txt")
        return processLog.answer(log, game.steamAppID) { steamThinksRunning(in: $0, appID: game.steamAppID) } ?? false
    }
    private static let folders = FileAnswer<[URL]>()
    private static let processLog = FileAnswer<Bool>()

    /// Steam's logs end lines with CR LF, which Swift reads as one character, so the split
    /// is on any newline; splitting on "\n" made the whole file one line and the launch
    /// and exit markers cancelled out.
    static func steamThinksRunning(in text: String, appID: String) -> Bool {
        var running = false
        for line in text.split(whereSeparator: { $0.isNewline }) {
            if line.contains("AppID \(appID) adding PID") || line.contains("AppID \(appID)") && line.contains("Game process added") { running = true }
            if line.contains("Remove \(appID) from running list") { running = false }
        }
        return running
    }

    func read() -> LinkState {
        let s = reading()
        let up = GameProbe.runningGame(game) != nil || GameProbe.steamThinksRunning(game)
        return LinkState(s.link, ok: s.ok, detail: s.detail, repair: s.repair, hint: s.hint, brief: s.brief, idle: s.idle, inPlay: up, step: s.step)
    }

    private func reading() -> LinkState {
        if let app = GameProbe.runningGame(game) {
            if let broken = layerWhileRunning(app) { return broken }
            let launched = app.isFinishedLaunching && app.activationPolicy == .regular
            if launched && !GameProbe.steamThinksRunning(game) {
                return LinkState(link, ok: true, detail: "running, started outside Steam" + runningSuffix,
                                 hint: "It works, and the pad still reaches it. Next time launch it from Steam so cloud saves and playtime are kept.",
                                 brief: "Launch from Steam next time for cloud saves")
            }
            return LinkState(link, ok: true, detail: launched ? "running" + runningSuffix : "starting")
        }
        if GameProbe.steamThinksRunning(game) {
            return LinkState(link, ok: false, detail: "closed, but Steam still shows it running", repair: game.relaunch)
        }
        if SteamProbe.installedSteam() != nil && !GameProbe.installed(game) {
            return LinkState(link, ok: false, detail: "not installed in this Steam library",
                             repair: game.install,
                             hint: "The button opens the game's page in Steam. Click Install there, wait for the download, then come back.",
                             brief: "Click Install in Steam, then come back")
        }
        if let broken = layerWhileIdle() { return broken }
        return LinkState(link, ok: true, detail: "not running", idle: true)
    }

    /// A few words after "running" saying how the pad is reaching the game right now.
    private var runningSuffix: String {
        switch game.path {
        case .sdl: return ""
        case .gameController: return ", reading the pad directly"
        case .keyMapper: return KeyMapper.shared.isFront ? ", pad pressing its keys" : ""
        }
    }

    // MARK: the game's own input layer

    /// Broken states that only show while the game is up.
    private func layerWhileRunning(_ app: NSRunningApplication) -> LinkState? {
        switch game.path {
        case .sdl:
            if PadBlock.processBlocked(pid: app.processIdentifier) {
                return LinkState(link, ok: false, detail: "running, needs a relaunch", repair: game.relaunch,
                                 hint: "An older Xenon Doctor left a setting that hides the pad from this game. It is cleared now, but the game read it when it started. Save, and relaunch it.",
                                 brief: "Started with the old block; relaunch")
            }
        case .gameController:
            if !FactorioConfig.controllerEnabled() {
                return LinkState(link, ok: false, detail: "running with keyboard and mouse input", repair: .enableFactorioPad,
                                 hint: "Factorio only listens to a pad when its input method is set to game controller. The button saves your game, flips the setting, and relaunches.",
                                 brief: "Input method is keyboard; the button flips it")
            }
            if !FactorioConfig.missing().isEmpty {
                return LinkState(link, ok: false, detail: "running, paddle actions not bound", repair: .enableFactorioPad,
                                 hint: "Factorio puts those on Steam Deck paddles this pad does not have. The button saves your game, binds them to L2 and R2 chords, and relaunches.",
                                 brief: "Paddle actions unbound; the button binds them")
            }
        case .keyMapper:
            if !KeyMapper.trusted {
                return keyMapperNotAllowed(running: true)
            }
        }
        return nil
    }

    /// Broken states worth showing before the game is launched, so the first launch works.
    private func layerWhileIdle() -> LinkState? {
        switch game.path {
        case .sdl:
            if GameProbe.stillBlocked() {
                return LinkState(link, ok: false, detail: "pad hidden from the game", repair: .clearPadBlock,
                                 hint: "A setting from an older Xenon Doctor is back in the login session and would blind the game. The button clears it.",
                                 brief: "Old controller block is back")
            }
        case .gameController:
            if !FactorioConfig.controllerEnabled() {
                return LinkState(link, ok: false, detail: "set to keyboard and mouse input", repair: .enableFactorioPad,
                                 hint: "Factorio only listens to a pad when its input method is set to game controller. One click sets it, and binds copy, paste, search and undo to the pad.",
                                 brief: "Input method is keyboard; the button sets it")
            }
            if !FactorioConfig.missing().isEmpty {
                return LinkState(link, ok: false, detail: "paddle actions not bound", repair: .enableFactorioPad,
                                 hint: "Factorio puts those on Steam Deck paddles this pad does not have. One click binds them to L2 and R2 chords.",
                                 brief: "Paddle actions unbound; the button binds them")
            }
        case .keyMapper:
            if !KeyMapper.trusted { return keyMapperNotAllowed(running: false) }
        }
        return nil
    }

    /// Off with `--no-repairs` and `--measure`, which only look and never change the Mac.
    static var mayHeal = true

    /// Whether the old block hides the pad. It is cleared on sight; the button is for one
    /// that comes back, or that this run may not clear.
    static func stillBlocked(_ blocked: () -> Bool = PadBlock.loginSessionBlocked, heal: () -> Void = Pin.heal) -> Bool {
        guard blocked() else { return false }
        guard mayHeal else { return true }
        heal()
        return blocked()
    }

    private func keyMapperNotAllowed(running: Bool) -> LinkState {
        LinkState(link, ok: false, detail: (running ? "running, " : "") + "pad cannot press its keys yet", repair: .openAccessibility,
                  hint: "Undertale cannot read a pad on a Mac, so Xenon Doctor presses keys for it. Turn on Xenon Doctor in the Accessibility list, then come back.",
                  brief: "Switch Xenon Doctor on in the Accessibility list")
    }
}
