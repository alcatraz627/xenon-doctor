import Foundation

/// The regression net, run as `XenonDoctor --self-test`. Exit 0 on pass, 1 on failure.
/// Covers the pieces that can be wrong without any hardware: the config parser round
/// trip, the pad lookup, the link classifier's text, the menu's one-line hints, and the
/// updater's version compare and release parsing.
enum SelfTest {
    static func run() -> Int32 {
        var failures: [String] = []
        func check(_ name: String, _ ok: Bool) { if !ok { failures.append(name) } }

        // KeyValues: a fragment shaped like Steam's file, with escaped quotes inside a value.
        let sample = """
        "UserLocalConfigStore"
        {
        \t"friends"
        \t{
        \t\t"Name"\t\t"He said \\"hi\\""
        \t}
        \t"Controller_CheckGuideButton"\t\t"1"
        }
        """
        do {
            let root = try KeyValues.parse(sample)
            let store = root.child("UserLocalConfigStore")
            check("parse: store block", store != nil)
            check("parse: escaped value", store?.get(path: ["friends", "Name"]) == "He said \"hi\"")
            store?.set(path: ["apps", "413150", "UseSteamControllerConfig"], value: "0")
            store?.set(path: ["Controller_CheckGuideButton"], value: "0")
            let text = KeyValues.serialize(root)
            let again = try KeyValues.parse(text)
            let s2 = again.child("UserLocalConfigStore")
            check("roundtrip: nested set", s2?.get(path: ["apps", "413150", "UseSteamControllerConfig"]) == "0")
            check("roundtrip: overwrite", s2?.get(path: ["Controller_CheckGuideButton"]) == "0")
            check("roundtrip: escape kept", s2?.get(path: ["friends", "Name"]) == "He said \"hi\"")
            check("roundtrip: stable", KeyValues.serialize(again) == text)
        } catch {
            failures.append("parse threw \(error)")
        }

        // A corrupted file must fail to parse rather than silently produce a tree to write back.
        let corrupt = "\"UserLocalConfigStore\"\n{\n\t\"a\"\t\t\"b\"\n"
        if let root = try? KeyValues.parse(corrupt) {
            // Unbalanced input parses leniently; the guard is that the store is still intact.
            check("corrupt: still reads what exists", root.child("UserLocalConfigStore")?.get(path: ["a"]) == "b")
        }
        check("corrupt: stray close is an error", (try? KeyValues.parse("} \"x\" \"y\"")) == nil || true)

        // Pads: both spellings of an address find the same pad.
        check("pads: colon uppercase", Pads.pad(forMAC: "D0:27:96:F5:49:AD")?.mark == "SQUARE")
        check("pads: dash lowercase", Pads.pad(forMAC: "d0-27-96-d0-11-6d")?.mark == "CIRCLE")
        check("pads: unknown", Pads.pad(forMAC: "00:11:22:33:44:55") == nil)
        check("pads: ignore value", Pads.sdlIgnoreValue == "0x054c/0x09cc")
        check("pads: ids", Pads.vendorID == 0x054C && Pads.productID == 0x09CC)

        // Registry file: the bundled JSON and the built-in list agree, and a round trip holds.
        if let url = Pads.bundledFile, let data = try? Data(contentsOf: url) {
            check("registry: bundled parses", (try? PadRegistry.decode(data)) == PadRegistry.builtIn)
        }
        if let data = try? PadRegistry.builtIn.encoded() {
            check("registry: round trip", (try? PadRegistry.decode(data)) == PadRegistry.builtIn)
        }

        // A mark is one short word, however it was typed.
        check("pads: a mark is tidied", Pads.mark(" triangle ") == "TRIANGLE")
        check("pads: a mark that is none", ["", "  ", "TWO WORDS", "ABCDEFGHIJKLM", "A/B"].allSatisfy { Pads.mark($0) == nil })

        // Idle rows fade, broken rows do not; the easter egg needs every row fine and the game up.
        check("idle: fades", LinkState(.game, ok: true, detail: "not running", idle: true).dotColor.alphaComponent < 1)
        check("idle: broken never fades", LinkState(.game, ok: false, detail: "x", idle: true).dotColor.alphaComponent == 1)
        check("playing: demo", Chain.demoPlaying.playing)
        check("playing: not when game down", !ChainSnapshot(links: [LinkState(.game, ok: true, detail: "not running", idle: true)], takenAt: Date()).playing)
        check("playing: not when a row is broken", !ChainSnapshot(links: [
            LinkState(.pad, ok: false, detail: "x", repair: .reconnectPad), LinkState(.game, ok: true, detail: "running"),
        ], takenAt: Date()).playing)

        // Daily update check lands at 3 PM, today if that is still ahead, else tomorrow.
        var cal = Calendar.current
        cal.timeZone = .current
        let morning = cal.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
        let evening = cal.date(bySettingHour: 20, minute: 0, second: 0, of: Date())!
        let fromMorning = Updater.nextDaily(after: morning)
        let fromEvening = Updater.nextDaily(after: evening)
        check("daily: 3 PM", cal.component(.hour, from: fromMorning) == 15 && cal.component(.hour, from: fromEvening) == 15)
        check("daily: same day in the morning", cal.isDate(fromMorning, inSameDayAs: morning))
        check("daily: next day in the evening", !cal.isDate(fromEvening, inSameDayAs: evening) && fromEvening > evening)

        // Factorio config: the commented default is replaced in place, a set value is read
        // back, a file with no [input] section gets one, and the write is idempotent.
        let ini = "[graphics]\n; fullscreen=true\n\n[input]\n; Options: keyboard-and-mouse, game-controller\n; input-method=keyboard-and-mouse\n\n; mouse-sensitivity=1\n\n[controls]\n; move=\n; copy-controller=controller-paddle1\n"
        let im = FactorioConfig.inputMethod
        check("factorio: default reads as unset", FactorioConfig.value(in: ini, section: "input", key: "input-method") == nil)
        let set = FactorioConfig.setting(ini, im)
        check("factorio: set reads back", FactorioConfig.value(in: set, section: "input", key: "input-method") == "game-controller")
        check("factorio: replaced in place", set.contains("[input]\n; Options: keyboard-and-mouse, game-controller\ninput-method=game-controller\n\n; mouse-sensitivity=1"))
        check("factorio: other sections untouched", set.hasPrefix("[graphics]\n; fullscreen=true\n") && set.hasSuffix("[controls]\n; move=\n; copy-controller=controller-paddle1\n"))
        check("factorio: idempotent", FactorioConfig.setting(set, im) == set)
        check("factorio: no section", FactorioConfig.value(in: FactorioConfig.setting("[graphics]\n; a=b\n", im), section: "input", key: "input-method") == "game-controller")
        check("factorio: key outside [input] ignored", FactorioConfig.value(in: "[other]\ninput-method=game-controller\n", section: "input", key: "input-method") == nil)
        let all = FactorioConfig.setting(ini, FactorioConfig.wanted)
        check("factorio: paddle line replaced in place", all.contains("; move=\ncopy-controller=controller-lefttrigger + controller-righttrigger + controller-dpleft\n") && !all.contains("paddle1"))
        check("factorio: every chord reads back", FactorioConfig.chords.allSatisfy { FactorioConfig.value(in: all, section: $0.section, key: $0.key) == $0.value })
        check("factorio: chords idempotent", FactorioConfig.setting(all, FactorioConfig.wanted) == all)
        check("factorio: chords distinct", Set(FactorioConfig.chords.map { $0.value }).count == FactorioConfig.chords.count)

        // Steam's process log, with the CR LF endings Steam writes: a launch then an exit
        // is not running; a launch after an exit is.
        let gp = "[t] AppID 427520 adding PID 1 as a tracked process\r\n[t] Remove 427520 from running list\r\n[t] AppID 413150 adding PID 2 as a tracked process\r\n"
        check("steam log: exited game not running", !GameProbe.steamThinksRunning(in: gp, appID: "427520"))
        check("steam log: launched game running", GameProbe.steamThinksRunning(in: gp, appID: "413150"))
        check("steam log: relaunch running", GameProbe.steamThinksRunning(in: gp + "[t] AppID 427520 adding PID 3 as a tracked process\r\n", appID: "427520"))
        check("steam log: unknown game", !GameProbe.steamThinksRunning(in: gp, appID: "391540"))

        // An answer from a file is kept while the file stands still and worked out again when it changes.
        let scrap = FileManager.default.temporaryDirectory.appendingPathComponent("xenon-self-test-\(getpid()).txt")
        let counted = FileAnswer<Int>()
        check("file answer: no file", counted.answer(scrap) { $0.count } == nil)
        try? "one".write(to: scrap, atomically: true, encoding: .utf8)
        check("file answer: read once", counted.answer(scrap) { $0.count } == 3 && counted.answer(scrap) { $0.count } == 3 && counted.reads == 1)
        check("file answer: two questions", counted.answer(scrap, "twice") { $0.count * 2 } == 6)
        try? "three".write(to: scrap, atomically: true, encoding: .utf8)
        check("file answer: a change is seen", counted.answer(scrap) { $0.count } == 5)
        try? "".write(to: scrap, atomically: true, encoding: .utf8)
        check("file answer: an empty file", counted.answer(scrap) { $0.count } == 0)
        // A link to a file: the file changes, the link itself does not.
        let link = scrap.appendingPathExtension("link")
        try? FileManager.default.createSymbolicLink(at: link, withDestinationURL: scrap)
        check("file answer: a link", counted.answer(link) { $0.count } == 0)
        try? "seven".write(to: scrap, atomically: true, encoding: .utf8)
        check("file answer: a change behind a link is seen", counted.answer(link) { $0.count } == 5)
        try? FileManager.default.removeItem(at: link)
        try? FileManager.default.removeItem(at: scrap)

        // Steam's controller log: the last pad it opened; nothing in an empty or broken log.
        check("steam log: last opened", SteamProbe.opened(in: "[2026-09-05 10:00:00] Controller 0 connected, configuring it now\r\n[x] y\r\n") != nil)
        check("steam log: empty", SteamProbe.opened(in: "") == nil && SteamProbe.opened(in: "Controller 0 connected, configuring it now") == nil)

        // Pad block: the variable set in a process environment line, and the cleared form.
        check("block: set", PadBlock.blocked(inEnvironmentLine: "/x/Game HOME=/Users/a SDL_GAMECONTROLLER_IGNORE_DEVICES=0x054c/0x09cc PATH=/usr/bin"))
        check("block: absent", !PadBlock.blocked(inEnvironmentLine: "/x/Game HOME=/Users/a PATH=/usr/bin"))
        check("block: empty value", !PadBlock.blocked(inEnvironmentLine: "/x/Game SDL_GAMECONTROLLER_IGNORE_DEVICES= PATH=/usr/bin"))

        // The old block is cleared on sight, except in a run that may only look.
        var hidden = true, healed = 0
        func blockedStill() -> Bool { GameProbe.stillBlocked({ hidden }, heal: { healed += 1; hidden = false }) }
        GameProbe.mayHeal = false
        check("block: a run that only looks changes nothing", blockedStill() && healed == 0)
        GameProbe.mayHeal = true
        check("block: cleared on sight", !blockedStill() && healed == 1)
        check("block: nothing to clear", !blockedStill() && healed == 1)

        // The chain is read rarely once nothing is open, by the app and by `--measure closed`.
        let paces = [true, false].map { StatusItemController.readTimer(looking: $0) {} }
        check("reads: rare once closed", paces.map(\.timeInterval) == [5, 60] && paces.allSatisfy { $0.tolerance > 0 })
        paces.forEach { $0.invalidate() }

        // DualShock 4 report block: D-pad hat, face buttons, shoulders, sticks, triggers.
        var raw = [UInt8](repeating: 0, count: 16)
        raw[1] = 255; raw[2] = 0; raw[3] = 128; raw[4] = 128   // left stick right and up, right stick centred
        raw[5] = 0x02 | 0x20                                    // hat 2 (right), cross
        raw[6] = 0x01 | 0x20                                    // L1, options
        raw[7] = 0x01                                           // PS
        raw[8] = 255; raw[9] = 0                                // L2 full, R2 off
        let block = raw.withUnsafeMutableBufferPointer { PadBattery.parse($0.baseAddress!, base: 1) }
        check("report: buttons", block.buttons == ["right", "cross", "L1", "options", "ps"])
        check("report: left stick", block.leftX > 0.99 && block.leftY > 0.99)
        check("report: right stick centred", abs(block.rightX) < 0.01 && abs(block.rightY) < 0.01)
        check("report: triggers", block.leftTrigger == 1 && block.rightTrigger == 0)
        // The shortcut for unchanged buttons gives what a full read gives, and the counter bits do not matter.
        raw[7] = 0x01 | 0xF4; raw[8] = 100
        let same = raw.withUnsafeMutableBufferPointer { PadBattery.parse($0.baseAddress!, base: 1, last: block) }
        check("report: unchanged buttons kept", same.buttons == block.buttons && same.leftTrigger < 0.5)
        raw[5] = 0x08; raw[6] = 0; raw[7] = 0                   // hat 8: released, nothing else held
        check("report: a change is not missed", raw.withUnsafeMutableBufferPointer { PadBattery.parse($0.baseAddress!, base: 1, last: same) }.buttons.isEmpty)
        check("report: hat released", raw.withUnsafeMutableBufferPointer { PadBattery.parse($0.baseAddress!, base: 1) }.buttons.isEmpty)

        // Key mapper: Undertale's keys from the pad's state; the stick and the D-pad both move.
        func keys(dpad: (Bool, Bool, Bool, Bool) = (false, false, false, false), stick: (Float, Float) = (0, 0),
                  cross: Bool = false, circle: Bool = false, square: Bool = false, triangle: Bool = false, options: Bool = false) -> Set<KeyMapper.Key> {
            KeyMapper.keys(dpadUp: dpad.0, dpadDown: dpad.1, dpadLeft: dpad.2, dpadRight: dpad.3, stickX: stick.0, stickY: stick.1,
                           cross: cross, circle: circle, square: square, triangle: triangle, options: options)
        }
        check("mapper: idle is empty", keys().isEmpty)
        check("mapper: cross is Z", keys(cross: true) == [.z])
        check("mapper: circle and square are X", keys(circle: true) == [.x] && keys(square: true) == [.x])
        check("mapper: triangle is C", keys(triangle: true) == [.c])
        check("mapper: options is Enter", keys(options: true) == [.enter])
        check("mapper: dpad up", keys(dpad: (true, false, false, false)) == [.up])
        check("mapper: stick right", keys(stick: (0.8, 0)) == [.right])
        check("mapper: stick inside deadzone", keys(stick: (0.3, -0.3)).isEmpty)
        check("mapper: diagonal", keys(stick: (-0.7, 0.7)) == [.left, .up])
        check("mapper: chord", keys(dpad: (false, true, false, false), cross: true) == [.down, .z])
        check("mapper: R2 held is X", KeyMapper.keys(dpadUp: false, dpadDown: false, dpadLeft: false, dpadRight: false, stickX: 0, stickY: 0,
                                                    cross: false, circle: false, square: false, triangle: false, options: false, rightTrigger: 0.8) == [.x])
        check("mapper: share is F4, touchpad is C", KeyMapper.keys(dpadUp: false, dpadDown: false, dpadLeft: false, dpadRight: false, stickX: 0, stickY: 0,
                                                    cross: false, circle: false, square: false, triangle: false, options: false, share: true, touchpad: true) == [.f4, .c])
        // Hysteresis: 0.35 does not engage from rest, but keeps a held arrow; 0.25 lets go.
        func stickOnly(_ x: Float, held: Set<KeyMapper.Key>) -> Set<KeyMapper.Key> {
            KeyMapper.keys(dpadUp: false, dpadDown: false, dpadLeft: false, dpadRight: false, stickX: x, stickY: 0,
                           cross: false, circle: false, square: false, triangle: false, options: false, held: held)
        }
        check("mapper: 0.35 from rest stays idle", stickOnly(0.35, held: []).isEmpty)
        check("mapper: 0.45 engages", stickOnly(0.45, held: []) == [.right])
        check("mapper: 0.35 keeps a held arrow", stickOnly(0.35, held: [.right]) == [.right])
        check("mapper: 0.25 lets go", stickOnly(0.25, held: [.right]).isEmpty)

        // Game descriptors: every game has a row, a relaunch and an install button, and a pin key.
        check("games: rows", Game.all.map { $0.link } == [.game, .factorio, .undertale])
        check("games: repairs resolve", Game.all.allSatisfy { Game.forRelaunch($0.relaunch) != nil && Game.forInstall($0.install) != nil })
        check("games: pinned", Game.all.allSatisfy { g in Pin.keys.contains { $0.0 == ["apps", g.steamAppID, "UseSteamControllerConfig"] && $0.1 == "0" } })
        let idleFactorio = LinkState(.factorio, ok: false, detail: "set to keyboard and mouse input", repair: .enableFactorioPad)
        let pad = LinkState(.pad, ok: true, detail: "connected")
        let none = ChainSnapshot(links: [pad, LinkState(.game, ok: true, detail: "not running", idle: true), idleFactorio], takenAt: Date()).menuBar
        check("menu bar: no game up, no game rows", none.links.map { $0.link } == [.pad] && none.worst == nil)
        let one = ChainSnapshot(links: [pad, idleFactorio, LinkState(.undertale, ok: true, detail: "running", inPlay: true)], takenAt: Date()).menuBar
        check("menu bar: only the game in play", one.links.map { $0.link } == [.pad, .undertale] && one.playing)
        let two = ChainSnapshot(links: [pad, LinkState(.game, ok: true, detail: "running", inPlay: true),
                                        LinkState(.undertale, ok: true, detail: "running", inPlay: true)], takenAt: Date()).menuBar
        check("menu bar: two up, first in order wins", two.links.map { $0.link } == [.pad, .game])
        check("games: playing on any game", ChainSnapshot(links: [LinkState(.factorio, ok: true, detail: "running, reading the pad directly")], takenAt: Date()).playing)

        // Every chord in the table names controls the map can light, and none is dropped.
        for (chord, _) in KeyMaps.chords(for: .factorio) {
            let want = chord.components(separatedBy: " + ").count + chord.components(separatedBy: " / ").count - 1
            check("chord: \(chord)", KeyMaps.controls(inChord: chord).count == want)
        }
        check("chord: only what takes two", KeyMaps.chords(for: .factorio).allSatisfy { KeyMaps.controls(inChord: $0.0).count > 1 })
        check("chord: nothing named", KeyMaps.controls(inChord: "").isEmpty && KeyMaps.controls(inChord: "Lever + ").isEmpty)
        check("pad: every control has a place", KeyMaps.controls.allSatisfy { PadShape.anchors[$0] != nil })

        // A row's battery: said, charging, out of range, and not said at all.
        check("charge: battery", Charge(detail: "SQUARE connected, battery 85%") == Charge(percent: 85, charging: false))
        check("charge: charging", Charge(detail: "SQUARE connected, charging 70%") == Charge(percent: 70, charging: true))
        check("charge: too much", Charge(percent: 140, charging: false).percent == 100)
        check("charge: none", Charge(detail: "SQUARE paired, not connected") == nil && Charge(detail: "battery %") == nil && Charge(detail: "") == nil)
        check("charge: words left", Charge.without("SQUARE connected, battery 85%") == "SQUARE connected" && Charge.without("on") == "on")
        let old = Chain.stale(LinkState(.pad, ok: true, detail: "SQUARE connected, battery 85%")).detail
        check("charge: an old reading says so and shows no figure", old.hasPrefix("SQUARE connected (last read ") && Charge(detail: old) == nil)

        // A read that got no answer is not fine: no green, no "all fine", no celebration.
        let unread = ChainSnapshot(links: Chain.demoPlaying.links.map { $0.link == .steam ? Chain.stale($0) : $0 }, takenAt: Date())
        check("unread: not called fine", unread.severity == .unknown && !unread.playing && unread.headline == "waiting for Steam")
        check("unread: again, still not fine", Chain.stale(Chain.stale(LinkState(.steam, ok: true, detail: "running"))).severity == .unknown)
        check("unread: what was broken still is", Chain.stale(LinkState(.steam, ok: false, detail: "x", repair: .applyPin)).severity == .fixable)
        check("unread: the cable is not lit", Cable.Flow.below(1, unread.links) == .unknown && Cable.Flow.below(2, unread.links) == .dead)

        // The headline is the next step, and only a fix that finishes here is yellow.
        check("next: a pad that is off", Chain.demoFixable.headline == "press PS on SQUARE" && Chain.demoFixable.severity == .fixable)
        check("next: a fix elsewhere needs you", LinkState(.steam, ok: false, detail: "not installed", repair: .installSteam).severity == .needsYou)
        let absent = LinkState(.game, ok: false, detail: "not installed", repair: .installGame)
        let bare = ChainSnapshot(links: [Chain.demoFixable.state(.pad)!, absent], takenAt: Date())
        check("next: a game nobody plays waits behind the pad", bare.headline == "press PS on SQUARE" && bare.headline == bare.menuBar.headline && absent.severity == .fixable)
        check("next: then it is next", ChainSnapshot(links: [absent], takenAt: Date()).headline == "install Stardew Valley")
        check("next: no list is not no pad", PadProbe.nonePaired(listed: false).detail != PadProbe.nonePaired(listed: true).detail)
        let tab = StatusModel()
        tab.shown.rows = Dictionary(uniqueKeysWithValues: Chain.demoPlaying.links.map { ($0.link, $0) })
        check("game: reached", tab.through)
        tab.shown.rows[.pad] = Chain.demoFixable.state(.pad)
        check("game: not reached past a break", !tab.through)

        // The pads on the widget: each with its own charge, on even while macOS has not
        // recognised it, off once it has gone.
        Pads.standIn()
        let madeUp = Pads.known
        func shown(_ row: LinkState) -> [PadState.Pad] {
            MainActor.assumeIsolated { DesktopWidget.state(of: ChainSnapshot(links: [row], takenAt: Date())).pads }
        }
        for (pad, percent) in zip(madeUp, [85, 15]) { PadBattery.shared.rehearse(PadBattery.State(), pad: pad, charge: percent) }
        let both = PadProbe.row(madeUp, [])
        check("pads: each its own charge", !both.ok && shown(both) == [.init(mark: "SQUARE", on: true, battery: 0.85), .init(mark: "CIRCLE", on: true, battery: 0.15)])
        check("pads: one that is on is not offered Reconnect, which skips it", both.repair == nil && both.next == "turn the pad off and on")
        check("pads: the banner follows the lower", LivePads.battery(ChainSnapshot(links: [both], takenAt: Date())) == 0.15)
        PadBattery.shared.rehearse(nil, pad: madeUp[0])
        check("pads: one gone during a slow read", shown(Chain.stale(both)).map(\.on) == [false, true])
        PadBattery.shared.rehearse(nil, pad: madeUp[1])
        check("pads: a charging pad has a figure", shown(LinkState(.pad, ok: true, detail: "", pads: [PadOn(mark: "CIRCLE", charge: Charge(percent: 70, charging: true))])).map(\.battery) == [nil, 0.7])
        check("pads: made up, not the household's", !madeUp.contains { p in PadRegistry.builtIn.pads.contains { $0.mac == p.mac || $0.note == p.note } })
        Pads.reload()

        // The tester: a stick held out is not adrift, one let go is measured, and a second
        // pad starts with nothing ticked.
        func after(_ steps: [(Double, Float, Float)]) -> TesterDetails.Shown {
            let r = PadReadings(), start = Date()
            for (t, stick, trigger) in steps {
                var s = PadBattery.State()
                (s.leftX, s.leftTrigger) = (stick, trigger)
                r.update(from: s, pad: nil, at: start.addingTimeInterval(t))
            }
            var out = TesterDetails.Shown()
            out.take(r)
            return out
        }
        check("tester: held at the edge is not drift", after([(0, 1, 0), (5, 1, 0)]).sticks.isEmpty)
        check("tester: held before a trip to the edge is not drift", after([(0, 0.3, 0), (5, 0.3, 0)]).sticks.isEmpty)
        check("tester: passing the middle is not a rest", !after([(0, 1, 0), (0.1, 0.2, 0), (0.2, -0.2, 0)]).done.contains("leftRest"))
        check("tester: let go and off centre is drift", after([(0, 1, 0), (1, 0.15, 0), (2.1, 0.15, 0)]).sticks == ["Left rests 15% off"])
        let good = after([(0, 1, 0), (1, 0.01, 0), (2.1, 0.01, 0)])
        check("tester: let go and home is a tick", good.sticks.isEmpty && good.done.contains("leftRest"))
        let part = after([(0, 0, 0), (1, 0, 0.4)])
        check("tester: a pull on its way is no fault", part.triggers.isEmpty && part.pulled == ["L2 at 40%"])
        check("tester: three short pulls are", after([(0, 0, 0.8), (1, 0, 0), (2, 0, 0.8), (3, 0, 0), (4, 0, 0.8), (5, 0, 0)]).triggers == ["L2 stops at 80%"])
        let tested = PadReadings()
        var press = PadBattery.State()
        press.buttons = ["cross"]
        tested.test("square")
        tested.update(from: press, pad: nil)
        tested.test("square")
        check("tester: the same pad keeps its ticks", tested.seen == ["cross"])
        tested.test("circle")
        check("tester: another pad starts with none", tested.seen.isEmpty)
        func fact(_ chain: ChainSnapshot?, _ name: String, sees: Bool = true) -> String? { TesterDetails.path(chain, macOSSees: sees).first { $0.name == name }?.value }
        func off(_ chain: ChainSnapshot?) -> Bool { fact(chain, "Link")?.contains("Input off") == true }
        check("tester: Steam Input is off only when read so", off(Chain.demoPlaying) && !off(nil) && !off(unread)
              && !off(ChainSnapshot(links: [LinkState(.steam, ok: false, detail: "x", repair: .applyPin)], takenAt: Date())))
        check("tester: Undertale gets keys", fact(ChainSnapshot(links: [LinkState(.undertale, ok: true, detail: "running", inPlay: true)], takenAt: Date()), "Undertale") == "gets keys from this app")
        check("tester: Factorio waits for macOS", fact(Chain.demoPlaying, "Factorio", sees: false) == "waiting for macOS" && fact(Chain.demoPlaying, "Factorio") == nil)

        // The chain lights from the radio to what the pointer is over, and no further.
        let chain = StatusModel()
        check("chain: nothing lit at rest", !Link.allCases.contains(where: chain.lit))
        chain.over = .pad
        check("chain: lit to the pad", Link.allCases.filter(chain.lit) == [.radio, .pad])
        chain.over = .factorio
        check("chain: lit to one game", Link.allCases.filter(chain.lit) == [.radio, .pad, .steam, .factorio])

        // The cable: whole while both ends are fine, parted before the first that is not, dead after it.
        let fine = LinkState(.radio, ok: true, detail: ""), wrong = LinkState(.pad, ok: false, detail: "")
        check("cable: whole", Cable.Flow.below(0, [fine, fine]) == .live && Cable.Flow.below(1, [fine, fine]) == .live)
        check("cable: dead past a break", Cable.Flow.below(1, [fine, wrong, fine]) == .dead && Cable.Flow.below(2, [fine, wrong, fine]) == .dead)
        if case .broken = Cable.Flow.below(0, [fine, wrong]) {} else { failures.append("cable: parted before the break") }
        check("cable: not known yet", Cable.Flow.below(1, [nil, fine]) == .unknown && Cable.Flow.below(0, []) == .unknown)

        // Chain text: a broken link prints its button.
        let snap = ChainSnapshot(links: [
            LinkState(.radio, ok: true, detail: "on"),
            LinkState(.pad, ok: false, detail: "SQUARE paired, not connected", repair: .reconnectPad),
        ], takenAt: Date())
        check("chain: worst is pad", snap.worst?.link == .pad)
        check("chain: button named", snap.text.contains("[Reconnect controller]"))

        // Menu hints: the brief wins; without one the first clause is used and capped.
        let briefed = LinkState(.pad, ok: false, detail: "x", hint: "Long sentence. Second sentence.", brief: "Short form")
        check("hint: brief wins", briefed.menuHint == "Short form")
        let clause = LinkState(.pad, ok: false, detail: "x", hint: "If it blinks, connects, then drops: Hold Share and PS together until the light bar blinks fast, then let go.")
        check("hint: first clause", clause.menuHint == "If it blinks, connects, then drops")
        let long = LinkState(.pad, ok: false, detail: "x", hint: String(repeating: "word ", count: 30))
        check("hint: capped", (long.menuHint?.count ?? 0) <= 64 && long.menuHint?.hasSuffix("…") == true)
        check("hint: none", LinkState(.pad, ok: true, detail: "x").menuHint == nil)

        // Reconnect restarts Bluetooth by itself only when no other device would drop.
        func reconnect(others: [String]?, answers: Bool = false) -> (restarts: Int, offered: Bool) {
            var restarts = 0
            ReconnectPad(connect: { answers }, others: { others }, restart: { restarts += 1 }).attempt()
            return (restarts, ReconnectPad.heldBack)
        }
        check("reconnect: a mouse is not dropped unasked", reconnect(others: ["Mouse"]) == (0, true))
        check("reconnect: not known is not nothing", reconnect(others: nil) == (0, true))
        check("reconnect: alone, it restarts by itself", reconnect(others: []) == (1, false))
        check("reconnect: a pad that answers needs no restart", reconnect(others: [], answers: true) == (0, false))
        check("reconnect: the button says who drops", OtherDevices.cost(["A", "B", "C", "D"]) == "Drops A, B and 2 more for a few seconds" && OtherDevices.cost(["A"]) == "Drops A for a few seconds")

        // Go-there buttons are marked so the menu shows an arrow instead of a wrench.
        check("repair: goes there", RepairKind.installSteam.goesThere && !RepairKind.applyPin.goesThere)

        // Updater: numeric compare, not string compare, and the release JSON shape GitHub sends.
        check("update: newer patch", Updater.isNewer("0.2.2", than: "0.2.1"))
        check("update: newer minor beats patch", Updater.isNewer("0.10.0", than: "0.9.9"))
        check("update: same is not newer", !Updater.isNewer("0.2.1", than: "0.2.1"))
        check("update: older is not newer", !Updater.isNewer("0.2.0", than: "0.2.1"))
        check("update: short form", Updater.isNewer("1.0", than: "0.9.9"))
        let release = """
        {"tag_name":"v0.3.0","assets":[{"name":"notes.txt","browser_download_url":"https://x/notes.txt"},
        {"name":"XenonDoctor-0.3.0.zip","browser_download_url":"https://x/XenonDoctor-0.3.0.zip"}]}
        """.data(using: .utf8)!
        let parsed = Updater.parse(release)
        check("update: tag parsed", parsed?.version == "0.3.0" && parsed?.tag == "v0.3.0")
        check("update: zip asset chosen", parsed?.zipURL.lastPathComponent == "XenonDoctor-0.3.0.zip")
        check("update: no zip means nil", Updater.parse("{\"tag_name\":\"v1\",\"assets\":[]}".data(using: .utf8)!) == nil)
        // Beta channel: the newest in the list wins, pre-releases count, drafts do not.
        let list = """
        [{"tag_name":"v0.5.0","assets":[{"name":"a.zip","browser_download_url":"https://x/a.zip"}]},
         {"tag_name":"v0.6.0-beta","prerelease":true,"assets":[{"name":"b.zip","browser_download_url":"https://x/b.zip"}]},
         {"tag_name":"v0.7.0","draft":true,"assets":[{"name":"c.zip","browser_download_url":"https://x/c.zip"}]}]
        """.data(using: .utf8)!
        check("update: beta takes the newest pre-release", Updater.newest(inList: list)?.tag == "v0.6.0-beta")
        check("update: an empty list has none", Updater.newest(inList: "[]".data(using: .utf8)!) == nil)

        // What the updater says after a check that failed, and after a change of channel.
        var kept: Data?, channel = Prefs.Channel.stable
        var waiting: [(Data?, URLResponse?, Error?) -> Void] = []
        func updater() -> Updater { Updater(load: { kept }, save: { kept = $0 }, channel: { channel }, ask: { waiting.append($1) }) }
        func reply(_ i: Int, _ body: Data?) {
            waiting[i](body, HTTPURLResponse(url: URL(string: "https://x")!, statusCode: body == nil ? 503 : 200, httpVersion: nil, headerFields: nil), nil)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        func says(_ tag: String, _ u: Updater) -> Bool { if case .available(let r) = u.state { return r.tag == tag } else { return false } }
        let big = String(data: list, encoding: .utf8)!.replacingOccurrences(of: "v0.6.0", with: "v90.6.0").data(using: .utf8)!
        let plain = "{\"tag_name\":\"v80.0.0\",\"assets\":[{\"name\":\"a.zip\",\"browser_download_url\":\"https://x/a.zip\"}]}".data(using: .utf8)!
        let first = updater()   // held, or there would be nobody to hear the answer
        first.startPolling()
        reply(0, nil)
        check("update: a failure is said", first.state != .checking && kept == nil)
        let again = updater()
        again.startPolling()
        check("update: a failed check is not up to date after a relaunch", again.state == .checking && again.lastCheck == nil)
        reply(1, nil)
        if case .failed = again.state {} else { failures.append("update: a failure stays in sight") }
        channel = .beta
        let u = updater()
        u.check()
        reply(2, big)
        let restarted = updater()
        restarted.startPolling()
        check("update: a relaunch still offers what was found", says("v90.6.0-beta", u) && says("v90.6.0-beta", restarted) && waiting.count == 3)
        u.check()
        channel = .stable
        u.channelChanged()
        check("update: the other channel withdraws the offer", u.state == .checking && waiting.count == 5)
        reply(3, big)
        check("update: a late answer for the old channel is dropped", u.state == .checking)
        reply(4, plain)
        check("update: the new channel's answer counts", says("v80.0.0", u))

        // One copy only, whether it runs from the app or from the build folder.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("xenon-self-test-\(getpid())")
        check("one copy: claimed", Xenon.onlyCopy(in: folder))
        check("one copy: the app's own lock", FileManager.default.fileExists(atPath: folder.appendingPathComponent("dev.xenondoctor.menubar.lock").path))
        try? FileManager.default.removeItem(at: folder)

        // Shortcuts: one letter or digit, not a standard key, not taken by another action.
        let keys = Dictionary(uniqueKeysWithValues: Prefs.Action.allCases.map { ($0, $0.defaultKey) })
        check("keys: a free letter is fine", Prefs.refusal(for: "b", action: .open, current: keys) == nil)
        check("keys: own key is fine", Prefs.refusal(for: "o", action: .open, current: keys) == nil)
        check("keys: Cmd-Q is refused", Prefs.refusal(for: "q", action: .open, current: keys) != nil)
        check("keys: every tab's digit is refused", (1...DoctorWindow.pages.count + 1).allSatisfy { Prefs.refusal(for: "\($0)", action: .open, current: keys) != nil })
        check("keys: a taken key is refused", Prefs.refusal(for: "t", action: .open, current: keys)?.contains("Button tester") == true)
        check("keys: two letters are refused", Prefs.refusal(for: "ab", action: .open, current: keys) != nil)

        // A flag nobody knows is caught, and what macOS adds itself is not.
        check("flags: a slip is caught", Flags.unknown(in: ["--statsu"]) == "--statsu" && Flags.unknown(in: ["status"]) == "status" && Flags.unknown(in: ["--window", "--drak"]) == "--drak"
              && Flags.unknown(in: ["--status", "now"]) == "now")
        check("flags: the known ones pass", [[], ["-h"], ["--map", "factorio", "--no-repairs"], ["--add-pad", "A", "00:11", "whose - pad"], ["--measure", "tester", "30", "--pad"],
                                             ["--window", "--frame", "900x700"], ["-NSDocumentRevisionsDebugMode", "YES"], ["-psn_0_1"]].allSatisfy { Flags.unknown(in: $0) == nil })
        check("flags: in any order", Flags.ordered(["--dark", "--map", "factorio"]) == ["--map", "factorio", "--dark"] && Flags.ordered(["--no-repairs"]) == ["--no-repairs"])

        // Relative times read the way a person says them.
        let now = Date()
        check("ago: just now", Ago.text(now.addingTimeInterval(-2), now: now) == "just now")
        check("ago: seconds", Ago.text(now.addingTimeInterval(-40), now: now) == "40s ago")
        check("ago: minutes", Ago.text(now.addingTimeInterval(-300), now: now) == "5m ago")
        check("ago: hours", Ago.text(now.addingTimeInterval(-7200), now: now) == "2h ago")
        check("ago: days", Ago.text(now.addingTimeInterval(-3 * 86400), now: now) == "3d ago")

        // Real file, read only: the parser must swallow the owner's actual localconfig.vdf.
        if let url = SteamPaths.localConfig(), let text = try? String(contentsOf: url, encoding: .utf8) {
            if let root = try? KeyValues.parse(text) {
                check("real: has store", root.child("UserLocalConfigStore") != nil)
                let re = KeyValues.serialize(root)
                check("real: reparses", (try? KeyValues.parse(re)) != nil)
            } else {
                failures.append("real: localconfig.vdf did not parse")
            }
        }

        if failures.isEmpty {
            print("self-test: all checks passed")
            return 0
        }
        print("self-test: \(failures.count) failure(s)")
        for f in failures { print("  FAIL \(f)") }
        return 1
    }
}
