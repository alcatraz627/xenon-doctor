import AppKit
import ClaudeMacKit
import SwiftUI

/// The two speeds and the one spring everything here moves with
/// (`~/.claude/features/mac-apps/motion.md`). Nil with Reduce Motion on.
enum Motion {
    static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var fast: Animation? { still ? nil : .timingCurve(0.2, 0, 0, 1, duration: 0.13) }
    static var slow: Animation? { still ? nil : .timingCurve(0.2, 0, 0, 1, duration: 0.26) }
    static var move: Animation? { still ? nil : .spring(response: 0.3, dampingFraction: 0.85) }
}

/// A pad's charge as its row says it: "battery 85%" or "charging 70%".
struct Charge: Equatable {
    let percent: Int
    let charging: Bool

    init(percent: Int, charging: Bool) { (self.percent, self.charging) = (min(max(percent, 0), 100), charging) }

    /// Nil when the row says nothing about a battery.
    init?(detail: String) {
        for (word, charging) in [("battery ", false), ("charging ", true)] {
            guard let r = detail.range(of: word), let n = Int(detail[r.upperBound...].prefix { $0.isNumber }) else { continue }
            self.init(percent: n, charging: charging)
            return
        }
        return nil
    }

    /// The row's words without the figure, for where the figure is drawn beside them.
    static func without(_ detail: String) -> String {
        guard Charge(detail: detail) != nil, let r = detail.range(of: ", battery ") ?? detail.range(of: ", charging ") else { return detail }
        return String(detail[..<r.lowerBound])
    }

    var color: Color { charging || percent >= 30 ? .green : percent >= 15 ? .orange : .red }
}

/// The battery as a picture and a figure: five cells that fill, one after the other.
struct BatteryView: View {
    let charge: Charge
    var height: CGFloat = 20
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: height * 0.4) {
            HStack(spacing: 1.5) {
                HStack(spacing: height * 0.09) {
                    ForEach(0..<5) { i in
                        // The last lit cell is part full, so 85% and 95% look different.
                        let fill = min(max(Double(charge.percent) / 20 - Double(i), 0), 1)
                        RoundedRectangle(cornerRadius: height * 0.11)
                            .fill(Color.primary.opacity(0.10))
                            .overlay(alignment: .leading) {
                                GeometryReader { g in
                                    RoundedRectangle(cornerRadius: height * 0.11).fill(charge.color.gradient).frame(width: g.size.width * fill)
                                }
                            }
                    }
                }
                .padding(height * 0.14)
                .frame(width: height * 2.1, height: height)
                .overlay(RoundedRectangle(cornerRadius: height * 0.26).strokeBorder(Color.primary.opacity(0.35), lineWidth: max(1, height * 0.06)))
                .overlay {
                    if charge.charging {
                        Image(systemName: "bolt.fill").font(.system(size: height * 0.62, weight: .black))
                            .foregroundStyle(scheme == .dark ? .white : .black)
                    }
                }
                Capsule().fill(Color.primary.opacity(0.35)).frame(width: height * 0.1, height: height * 0.36)
            }
            Text("\(charge.percent)%").font(.system(size: height * 0.92, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(charge.percent < 30 && !charge.charging ? charge.color : .primary)
        }
        .animation(Motion.slow, value: charge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(charge.charging ? "Charging, \(charge.percent)%" : "Battery \(charge.percent)%")
    }
}

/// A dot that breathes while the game runs. macOS moves it, so the app does nothing
/// between breaths; it holds still while hidden and with Reduce Motion on.
struct BreathingDot: NSViewRepresentable {
    func makeNSView(context: Context) -> DotView { DotView() }
    func updateNSView(_ v: DotView, context: Context) {}

    final class DotView: SettingsKit.BannerView {
        private let dot = CALayer(), halo = CALayer()
        override init() {
            super.init()
            stage.addSublayer(halo)
            stage.addSublayer(dot)
        }
        required init?(coder: NSCoder) { fatalError("not used") }
        override func place() {
            let d = min(bounds.width, bounds.height)
            for (l, size, alpha) in [(halo, d, 0.28), (dot, d * 0.6, 1.0)] {
                l.frame = CGRect(x: bounds.midX - size / 2, y: bounds.midY - size / 2, width: size, height: size)
                l.cornerRadius = size / 2
                l.backgroundColor = NSColor.systemGreen.withAlphaComponent(alpha).cgColor
            }
        }
        override func move() {
            for (l, key, from, to) in [(dot, "opacity", 1.0, 0.45), (halo, "transform.scale", 0.6, 1.0)] {
                let a = CABasicAnimation(keyPath: key)
                (a.fromValue, a.toValue, a.duration, a.autoreverses, a.repeatCount) = (from, to, 1.4, true, .infinity)
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                a.isRemovedOnCompletion = false
                l.add(a, forKey: key)
            }
        }
    }
}

/// A light that runs down a cable now and then: the pad's presses on their way to the
/// game. Drawn and moved by macOS, like the dot above.
struct Runner: NSViewRepresentable {
    /// Seconds before this stretch lights, so a row of them reads as one light going down.
    var after: Double = 0
    static let lap = 4.2, pass = 0.5

    func makeNSView(context: Context) -> RunnerView { RunnerView() }
    func updateNSView(_ v: RunnerView, context: Context) {
        guard v.after != after else { return }
        v.after = after
        v.refresh(restart: true)
    }

    final class RunnerView: SettingsKit.BannerView {
        var after = 0.0
        private let light = CAGradientLayer()
        override init() {
            super.init()
            stage.addSublayer(light)
        }
        required init?(coder: NSCoder) { fatalError("not used") }
        private var long: CGFloat { min(bounds.height, 26) }
        override func place() {
            light.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: long)
            light.position = CGPoint(x: bounds.midX, y: bounds.maxY + long / 2)
            light.cornerRadius = bounds.width / 2
            light.colors = [NSColor.white.cgColor, NSColor.white.withAlphaComponent(0).cgColor]
            (light.startPoint, light.endPoint) = (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1))
        }
        override func move() {
            let a = CAKeyframeAnimation(keyPath: "position.y")
            let top = bounds.maxY + long / 2, bottom = bounds.minY - long / 2
            a.values = [top, top, bottom, bottom]
            a.keyTimes = [0, after / Runner.lap, (after + Runner.pass) / Runner.lap, 1].map { NSNumber(value: $0) }
            (a.duration, a.repeatCount, a.isRemovedOnCompletion) = (Runner.lap, .infinity, false)
            light.add(a, forKey: "run")
        }
    }
}

/// A button that gives a little under the press and lights under the pointer.
struct SoftButton: ButtonStyle {
    var lit = false
    var tint: Color = .primary

    func makeBody(configuration c: Configuration) -> some View { Face(c: c, lit: lit, tint: tint) }

    private struct Face: View {
        let c: Configuration, lit: Bool, tint: Color
        @State private var over = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            c.label
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(tint.opacity(enabled && (over || lit) ? (c.isPressed ? 0.20 : 0.11) : 0)))
                .contentShape(Rectangle())
                .scaleEffect(c.isPressed && !Motion.still ? 0.94 : 1)
                .opacity(enabled ? 1 : 0.4)
                .animation(Motion.fast, value: c.isPressed)
                .animation(Motion.fast, value: over)
                .onHover { over = $0 }
        }
    }
}

/// The one button that fixes what is wrong: filled, in the colour of the trouble.
struct FixButton: ButtonStyle {
    let tint: Color
    var lit = false

    func makeBody(configuration c: Configuration) -> some View { Face(c: c, tint: tint, lit: lit) }

    private struct Face: View {
        let c: Configuration, tint: Color, lit: Bool
        @State private var over = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            c.label
                .foregroundStyle(Color.black.opacity(0.85))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.gradient).brightness(over || lit ? 0.08 : 0))
                .shadow(color: tint.opacity(enabled && (over || lit) ? 0.55 : 0), radius: 7)
                .scaleEffect(c.isPressed && !Motion.still ? 0.96 : 1)
                .opacity(enabled ? 1 : 0.45)
                .animation(Motion.fast, value: c.isPressed)
                .animation(Motion.fast, value: over)
                .onHover { over = $0 }
        }
    }
}

/// A control's name drawn as a key: the face buttons as their signs, the rest in words.
struct KeyCap: View {
    let key: String
    var on = false
    var lit = false
    var size: CGFloat = 11

    var body: some View {
        let sign = PadShape.faceColors[key]
        Group {
            if let sign {
                SignShape(key: key).fill(on || lit ? Color(nsColor: sign) : .secondary).frame(width: size, height: size)
            } else if let arrow = ["up": "arrowtriangle.up.fill", "down": "arrowtriangle.down.fill", "left": "arrowtriangle.left.fill", "right": "arrowtriangle.right.fill"][key] {
                Image(systemName: arrow).font(.system(size: size * 0.7))
            } else {
                Text(short).font(.system(size: size * 0.92, weight: .semibold, design: .rounded))
            }
        }
        .foregroundStyle(on ? .primary : .secondary)
        .frame(minWidth: size * 1.5, minHeight: size * 1.7).padding(.horizontal, size * 0.35)
        .background(RoundedRectangle(cornerRadius: size * 0.45, style: .continuous)
            .fill(on ? Color.green.opacity(0.22) : Color.primary.opacity(lit ? 0.20 : 0.08)))
        .overlay(RoundedRectangle(cornerRadius: size * 0.45, style: .continuous)
            .strokeBorder(on ? Color.green.opacity(0.7) : Color.primary.opacity(lit ? 0.45 : 0.14)))
        .accessibilityLabel(KeyMaps.name(key))
        .accessibilityValue(on ? "done" : "")
    }

    private var short: String {
        switch key {
        case "leftStick": return "L stick"
        case "rightStick": return "R stick"
        default: return KeyMaps.name(key)
        }
    }

    private struct SignShape: Shape {
        let key: String
        func path(in r: CGRect) -> Path {
            let p = PadShape.sign(key, size: r.width * 0.46, line: r.width * 0.15)
            return Path(p.cgPath).applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: r.midX, ty: r.midY))
        }
    }
}
