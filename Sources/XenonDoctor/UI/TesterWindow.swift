import AppKit
import GameController

/// What one pad sends right now, plus what has been seen since its test began, so the
/// tester can tick off "every face button pressed" style checks and warn about a stick that
/// does not come back to the middle or a trigger that stops short.
final class PadReadings {
    var connected = false
    var name = ""
    var battery: Float = -1
    var pressed = Set<String>()
    var seen = Set<String>()
    var leftStick = CGPoint.zero
    var rightStick = CGPoint.zero
    var leftTrigger: Float = 0
    var rightTrigger: Float = 0
    private(set) var left = Stick(), right = Stick(), l2 = Pull(), r2 = Pull()
    /// Which pad the results belong to.
    private(set) var pad: String?

    /// How far a stick has gone, and where it settles once it is let go.
    struct Stick {
        private(set) var far: CGFloat = 0
        /// How far from the middle it rests. Only known after a trip to the edge and a
        /// second of holding still well inside it, so a stick held out is not called adrift.
        private(set) var rest: CGFloat?
        private var still: (at: CGPoint, since: Date)?

        mutating func take(_ p: CGPoint, _ now: Date) {
            let out = hypot(p.x, p.y)
            far = max(far, out)
            guard far > 0.9, out < 0.5 else { still = nil; return }
            guard let s = still, hypot(p.x - s.at.x, p.y - s.at.y) < 0.03 else { still = (p, now); return }
            if now.timeIntervalSince(s.since) >= 1 { rest = min(rest ?? 1, out) }
        }
    }

    /// How far a trigger has gone. It is called short only after three whole pulls, so one
    /// still on its way is not.
    struct Pull {
        private(set) var far: Float = 0
        private var pulls = 0, pulling = false
        var full: Bool { far > 0.95 }
        var short: Bool { pulls >= 3 && !full }
        var started: Bool { far > 0.3 && !full }

        mutating func take(_ v: Float) {
            far = max(far, v)
            if v > 0.3 { pulling = true } else if v < 0.1, pulling { (pulling, pulls) = (false, pulls + 1) }
        }
    }

    func reset() {
        seen.removeAll()
        (left, right, l2, r2) = (Stick(), Stick(), Pull(), Pull())
    }

    /// Says whose readings come next. Another pad starts with nothing ticked.
    func test(_ id: String) {
        guard id != pad else { return }
        pad = id
        reset()
    }

    /// From the pad's own report, the source every surface now shares.
    func update(from s: PadBattery.State, pad: KnownPad?, at now: Date = Date()) {
        connected = true
        name = pad.map { "\($0.mark) pad" } ?? "Stratos Xenon"
        battery = -1
        pressed = s.buttons
        seen.formUnion(s.buttons)
        take(CGPoint(x: CGFloat(s.leftX), y: CGFloat(s.leftY)), CGPoint(x: CGFloat(s.rightX), y: CGFloat(s.rightY)), s.leftTrigger, s.rightTrigger, now)
    }

    /// From macOS's game controller layer, kept as the fallback when no report has come.
    func update(from c: GCController) {
        connected = true
        name = c.vendorName ?? "controller"
        battery = c.battery?.batteryLevel ?? -1
        guard let g = c.extendedGamepad else { return }
        pressed.removeAll()
        func b(_ key: String, _ input: GCControllerButtonInput?) {
            guard let i = input, i.isPressed else { return }
            pressed.insert(key); seen.insert(key)
        }
        b("cross", g.buttonA); b("circle", g.buttonB); b("square", g.buttonX); b("triangle", g.buttonY)
        b("L1", g.leftShoulder); b("R1", g.rightShoulder)
        b("L3", g.leftThumbstickButton); b("R3", g.rightThumbstickButton)
        b("share", g.buttonOptions); b("options", g.buttonMenu); b("ps", g.buttonHome)
        if let ds = g as? GCDualShockGamepad { b("touchpad", ds.touchpadButton) }
        b("up", g.dpad.up); b("down", g.dpad.down); b("left", g.dpad.left); b("right", g.dpad.right)
        func at(_ p: GCControllerDirectionPad) -> CGPoint { CGPoint(x: CGFloat(p.xAxis.value), y: CGFloat(p.yAxis.value)) }
        take(at(g.leftThumbstick), at(g.rightThumbstick), g.leftTrigger.value, g.rightTrigger.value, Date())
    }

    private func take(_ l: CGPoint, _ r: CGPoint, _ lt: Float, _ rt: Float, _ now: Date) {
        (leftStick, rightStick, leftTrigger, rightTrigger) = (l, r, lt, rt)
        left.take(l, now); right.take(r, now)
        l2.take(lt); r2.take(rt)
    }
}
