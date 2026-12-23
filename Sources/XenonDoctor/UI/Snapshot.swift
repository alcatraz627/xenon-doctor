import AppKit
import ClaudeMacKit
import SwiftUI

/// `--snapshot <dir>` draws every surface to a PNG without showing a window or touching
/// launchd, Steam or the pad: the panel, the hover card and the window at every tab and
/// Settings page, for each state, in light and dark. The states a pointer or a pad makes
/// are drawn too, by sending the views the calls those would. Translucency does not show in a
/// drawn image; that part is checked on the real screen.
enum Snapshot {
    static func run(into dir: URL) -> Int32 {
        Pads.standIn()   // a picture gets shared; the household's addresses and notes do not
        PadList.shared.looks = false   // and nothing here asks macOS about Bluetooth
        PadList.shared.found = .some([.init(name: "Wireless Controller", mac: "00:00:5E:00:53:03")])
        Prefs.keeps = false
        Prefs.shared.textSize = .medium
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // The first read in progress: Bluetooth and Steam have answered, the pad has not.
        let arrived: [Link: LinkState] = [
            .radio: Chain.demoFixable.state(.radio)!,
            .steam: Chain.demoFixable.state(.steam)!,
            .game: Chain.demoFixable.state(.game)!,
        ]
        struct State { let name: String; let snap: ChainSnapshot?; var arrived: [Link: LinkState] = [:]; var checking = false; var busy: RepairKind? = nil }
        let states: [State] = [
            State(name: "fixable", snap: Chain.demoFixable),
            State(name: "heldback", snap: Chain.demoHeldBack),
            State(name: "needsyou", snap: Chain.demoNeedsYou),
            State(name: "playing", snap: Chain.demoPlaying),
            State(name: "loading", snap: nil, arrived: arrived),
            State(name: "checking", snap: Chain.demoFixable, checking: true),
            State(name: "working", snap: Chain.demoFixable, busy: .reconnectPad),
            State(name: "lowbattery", snap: Chain.demoLow),
            State(name: "lastreading", snap: ChainSnapshot(links: Chain.demoPlaying.links.map { [.pad, .steam].contains($0.link) ? Chain.stale($0) : $0 }, takenAt: Date())),
        ]
        var written = 0
        var failed: [String] = []
        for (look, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            NSApp.appearance = NSAppearance(named: look)
            func put(_ title: String, _ view: NSView) {
                let file = dir.appendingPathComponent("\(title)-\(name).png")
                if write(view, to: file, appearance: look) { written += 1 } else { failed.append(file.lastPathComponent) }
            }
            for st in states {
                let stateName = st.name
                let model = XenonModel()
                model.snapshot = st.snap
                model.arrived = st.arrived
                model.checking = st.checking
                model.busy = st.busy
                model.update = .upToDate
                model.lastUpdateCheck = Date().addingTimeInterval(-7200)
                let jobs: [(String, NSView)] = [
                    ("panel", host(PanelView(model: model))),
                    ("hover", host(HoverCard(model: model))),
                    ("status", DoctorWindow.view(model: model, place: "status")),
                ]
                for (surface, view) in jobs { put("\(surface)-\(stateName)", view) }
            }
            for (title, view) in lit() + tabs() { put(title, view()) }
            let model = XenonModel()
            model.update = .upToDate
            model.lastUpdateCheck = Date().addingTimeInterval(-7200)
            model.snapshot = Chain.demoPlaying
            for page in DoctorWindow.pages + DoctorWindow.settings where page.id != "status" {
                put("window-\(page.id)", DoctorWindow.view(model: model, place: page.id))
            }
            // What Settings says to a mark or a key it cannot take, and with nothing to add.
            let list = PadList.shared, was = list.found, page = NSSize(width: 720, height: 520)
            if case .some(let new) = was {
                list.marks[new[0].mac] = "SQUARE"
                list.add(new[0])   // refused before anything is written
            }
            put("settings-mark-refused", ground(host(GeneralPage(model: model), size: page), page, keep: nil))
            let taken = Prefs.refusal(for: "t", action: .open, current: Prefs.shared.keys)
            put("settings-key-refused", ground(host(KeyboardPage(refused: taken.map { (.open, $0) }), size: page), page, keep: nil))
            list.found = .none
            put("settings-nothing-new", ground(host(GeneralPage(model: model), size: page), page, keep: nil))
            list.found = was
            list.marks = [:]
            list.forget()
            // Every surface again at the two ends of the text size, where words run out of room.
            for size in [SettingsKit.Size.smallest, .largest] {
                Prefs.shared.textSize = size
                let low = XenonModel()
                (low.snapshot, low.update, low.lastUpdateCheck) = (Chain.demoHeldBack, .upToDate, Date().addingTimeInterval(-7200))
                let views: [(String, NSView)] = [("panel", host(PanelView(model: low))), ("hover", host(HoverCard(model: low)))]
                    + (DoctorWindow.pages + DoctorWindow.settings).map { ($0.id, DoctorWindow.view(model: low, place: $0.id)) }
                for (surface, view) in views { put("\(size.rawValue)-\(surface)", view) }
                put("\(size.rawValue)-map-factorio", tabs().first { $0.0 == "map-factorio" }!.1())
            }
            Prefs.shared.textSize = .medium
        }
        print("snapshot: \(written) images in \(dir.path)")
        if !failed.isEmpty { print("snapshot: FAIL could not draw \(failed.joined(separator: ", "))") }
        return failed.isEmpty ? 0 : 1
    }

    /// The rows and tiles as they look under the pointer.
    private static func lit() -> [(String, () -> NSView)] {
        func status(_ snap: ChainSnapshot, _ over: Link, _ size: NSSize = NSSize(width: 640, height: 580)) -> NSView {
            let pane = StatusPane()
            pane.update(snap, busy: nil)
            pane.model.over = over
            return ground(pane.scrollView(), size, keep: pane)   // the pointer is made up: SwiftUI takes none from a hidden window
        }
        func panel(_ snap: ChainSnapshot, _ over: Link) -> NSView {
            let model = XenonModel()
            model.snapshot = snap
            return host(PanelView(model: model, over: over))
        }
        return [
            ("status-playing-over-game", { status(Chain.demoPlaying, .game) }), ("status-fixable-over-pad", { status(Chain.demoFixable, .pad) }),
            ("status-small", { status(Chain.demoNeedsYou, .steam, NSSize(width: 560, height: 400)) }),
            ("panel-playing-over-steam", { panel(Chain.demoPlaying, .steam) }), ("panel-fixable-over-pad", { panel(Chain.demoFixable, .pad) }),
        ]
    }

    /// The tester, the map and the guide: at rest, under a pointer, and with a made-up pad.
    private static func tabs() -> [(String, () -> NSView)] {
        let pad = Pads.known[0]
        func state(_ keys: Set<String>, l: (Float, Float) = (0, 0), r: (Float, Float) = (0, 0), pull: (Float, Float) = (0, 0)) -> PadBattery.State {
            var s = PadBattery.State()
            (s.buttons, s.leftX, s.leftY, s.rightX, s.rightY, s.leftTrigger, s.rightTrigger) = (keys, l.0, l.1, r.0, r.1, pull.0, pull.1)
            return s
        }
        func tester(_ s: PadBattery.State?, _ size: NSSize = NSSize(width: 640, height: 580), over: String? = nil, press: String? = nil, step: (String, [String])? = nil,
                    chain: ChainSnapshot = Chain.demoPlaying, two: Bool = false, before: [PadBattery.State] = []) -> NSView {
            let pane = TesterPane()
            pane.frame.size = size
            pane.update(chain, busy: nil)
            PadBattery.shared.rehearse(s, pad: pad, charge: 85)
            if two { PadBattery.shared.rehearse(s, pad: Pads.known[1], charge: 40) }
            pane.readings.test(pad.bareMAC)
            for (i, b) in before.enumerated() { pane.readings.update(from: b, pad: pad, at: Date().addingTimeInterval(Double(i - before.count) * 2)) }
            pane.start()
            for p in Pads.known { PadBattery.shared.rehearse(nil, pad: p) }
            return ground(pane, size, keep: nil) {
                guard let scene = pane.scene else { return }
                if let key = over ?? press, let at = scene.place(of: key), let e = mouse(press == nil ? .mouseMoved : .leftMouseDown, at, in: scene) {
                    press == nil ? scene.mouseMoved(with: e) : scene.mouseDown(with: e)
                }
                if let step { pane.details.point(at: step.0, step.1) }
            }
        }
        func map(_ game: Game, _ s: PadBattery.State?, _ size: NSSize = NSSize(width: 640, height: 580), over: String? = nil, chord: Int? = nil) -> NSView {
            let pane = MapPane()
            PadBattery.shared.rehearse(s, pad: pad)
            pane.select(game)
            pane.start()
            PadBattery.shared.rehearse(nil, pad: pad)
            return ground(pane, size, keep: nil) {
                if let over, let e = mouse(.mouseMoved, pane.map.place(of: over), in: pane.map) { pane.map.mouseMoved(with: e) }
                if let chord, let e = mouse(.mouseMoved, .zero, in: pane.cells[chord]) { pane.cells[chord].mouseEntered(with: e) }
                pane.map.settle()
            }
        }
        let small = NSSize(width: 560, height: 400), large = NSSize(width: 960, height: 760)
        return [
            ("tester-nopad", { tester(nil, chain: Chain.demoHeldBack) }), ("tester-nopad-over-step", { tester(nil, step: ("hold", ["share", "ps"]), chain: Chain.demoFixable) }),
            ("tester-drift", { tester(state([], l: (0.15, 0)), two: true, before: [state([], l: (0.95, 0), pull: (0.8, 0)), state([], l: (0.15, 0)), state([], l: (0.15, 0), pull: (0.8, 0)), state([], l: (0.15, 0)),
                                                                     state([], l: (0.15, 0), pull: (0.8, 0)), state([], l: (0.15, 0))]) }),
            ("tester-idle", { tester(state([])) }), ("tester-over-cross", { tester(state([]), over: "cross") }), ("tester-click-r2", { tester(state([]), press: "R2") }),
            ("tester-pressed", { tester(state(["cross", "up", "L1", "touchpad"], l: (-0.8, 0.6), r: (0.9, -0.2), pull: (0.4, 1))) }),
            ("tester-small", { tester(nil, small, chain: Chain.demoFixable) }), ("tester-large", { tester(state(["triangle"]), large) }),
            ("map-stardew", { map(.stardew, nil) }), ("map-over-square", { map(.stardew, state([]), over: "square") }),
            ("map-pressed", { map(.undertale, state(["cross", "left"], r: (0.9, 0))) }),
            ("map-factorio-chord", { map(.factorio, state([]), chord: 16) }), ("map-factorio-over-r2", { map(.factorio, nil, large, over: "R2") }),
            ("map-small", { map(.factorio, nil, small) }), ("map-factorio", { map(.factorio, nil, NSSize(width: 720, height: 535)) }),
            ("guide", { ground(GuideWindow.scrollView(), NSSize(width: 640, height: 580), keep: nil) }),
            ("guide-jump", {
                let guide = GuideScroll()
                return ground(guide, NSSize(width: 640, height: 580), keep: nil) { guide.go(to: 3) }
            }),
            ("guide-end", {
                let guide = GuideWindow.scrollView()
                return ground(guide, NSSize(width: 640, height: 580), keep: nil) { guide.documentView?.scroll(NSPoint(x: 0, y: 1e5)) }
            }),
        ]
    }

    /// A pointer event at a point of a view, as macOS would send it.
    private static func mouse(_ type: NSEvent.EventType, _ at: CGPoint, in v: NSView) -> NSEvent? {
        NSEvent.mouseEvent(with: type, location: v.convert(at, to: nil), modifierFlags: [], timestamp: 0, windowNumber: v.window?.windowNumber ?? 0,
                           context: nil, eventNumber: 0, clickCount: type == .leftMouseDown ? 1 : 0, pressure: 1)
    }

    /// A view on the window's own colour, as large as asked. `then` runs once it is in its
    /// window and laid out, which is when a pointer could reach it.
    private static func ground(_ v: NSView, _ size: NSSize, keep: AnyObject?, then: (() -> Void)? = nil) -> NSView {
        let g = Ground(frame: NSRect(origin: .zero, size: size))
        (g.keep, g.then) = (keep, then)
        v.frame = g.bounds
        v.autoresizingMask = [.width, .height]
        g.addSubview(v)
        return g
    }
    private final class Ground: NSView {
        var keep: AnyObject?
        var then: (() -> Void)?
        override func draw(_ r: NSRect) { NSColor.windowBackgroundColor.setFill(); r.fill() }
    }

    /// The 3D pad inside a view, which a drawn picture leaves out.
    private static func scene(in v: NSView) -> ControllerView? {
        v as? ControllerView ?? v.subviews.lazy.compactMap(scene).first
    }

    private static func host<V: View>(_ view: V, size: NSSize? = nil) -> NSView {
        let h = NSHostingView(rootView: view)
        h.frame = NSRect(origin: .zero, size: size ?? h.fittingSize)
        return h
    }

    /// Draws a view offscreen into a PNG. A view smaller than 20 points either way is
    /// reported as a failure: it means the layout collapsed.
    private static func write(_ view: NSView, to file: URL, appearance: NSAppearance.Name) -> Bool {
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        if let then = (view as? Ground)?.then {
            view.layoutSubtreeIfNeeded()
            then()
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
            view.layoutSubtreeIfNeeded()
        }
        let bounds = view.bounds
        guard bounds.width >= 20, bounds.height >= 20, let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return false }
        view.cacheDisplay(in: bounds, to: rep)
        if let pad = scene(in: view), let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            pad.snapshot().draw(in: pad.convert(pad.bounds, to: view))
            for label in pad.subviews where !label.isHidden {
                guard let r = label.bitmapImageRepForCachingDisplay(in: label.bounds) else { continue }
                label.cacheDisplay(in: label.bounds, to: r)
                let at = label.convert(label.bounds, to: view)
                NSBezierPath(roundedRect: at, xRadius: at.height / 2, yRadius: at.height / 2).setClip()
                r.draw(in: at)
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        do { try png.write(to: file) } catch { print("snapshot: could not write \(file.path): \(error)"); return false }
        return true
    }
}
