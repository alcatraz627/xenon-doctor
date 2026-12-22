import AppKit
import GameController
import SwiftUI

/// The Button tester tab: the 3D pad over a panel that says which pad it is and what is
/// left to try. With no pad, the panel says how to turn one on, and pointing at a step
/// lights its buttons on the model.
///
/// The model is made when the tab first shows, because it is most of the app's memory, and
/// then kept: letting a SceneKit view go in mid-move leaves its 60-a-second clock running.
/// The pad is read thirty times a second while one is connected and the tab can be seen,
/// and twice a second otherwise.
final class TesterPane: NSView {
    private(set) var scene: ControllerView?
    let details = TesterDetails()
    private lazy var lower = NSHostingView(rootView: TesterPanel(details: details))
    private var lowerHeight: CGFloat = 170
    private var timer: Timer?
    private let readings = PadReadings()
    private weak var home: NSWindow?
    private var watches: [NSObjectProtocol] = []

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 640, height: 580))
        translatesAutoresizingMaskIntoConstraints = true
        autoresizingMask = [.width, .height]
        details.onReset = { [weak self] in self?.readings.reset(); self?.read() }
        details.onHint = { [weak self] in self?.scene?.hinted = $0 }
        details.onHeight = { [weak self] h in
            guard let self, abs(h - self.lowerHeight) > 0.5 else { return }
            self.lowerHeight = h
            self.needsLayout = true
        }
        let center = NotificationCenter.default
        watches = [
            center.addObserver(forName: PadBattery.padsChanged, object: nil, queue: .main) { [weak self] _ in
                if self?.timer != nil { self?.tick() }
            },
            center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] n in
                guard let self, let w = n.object as? NSWindow, w === self.home else { return }
                self.stop()
                self.scene?.rest()
            },
        ]
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    deinit { watches.forEach(NotificationCenter.default.removeObserver) }

    private func build() {
        if lower.superview == nil {
            lower.sizingOptions = []
            addSubview(lower)
        }
        guard scene == nil else { return }
        let s = ControllerView(frame: NSRect(x: 0, y: 0, width: 600, height: 300))
        s.readings = readings
        s.onHover = { [weak self] in self?.details.pointed = $0 }
        addSubview(s, positioned: .below, relativeTo: lower)
        scene = s
        needsLayout = true
    }

    /// The panel keeps its natural height while the pad has room; past that it scrolls.
    override func layout() {
        super.layout()
        let low = min(lowerHeight, max(bounds.height - 210, 120))
        lower.frame = NSRect(x: 0, y: 0, width: bounds.width, height: low)
        scene?.frame = NSRect(x: 12, y: low, width: max(bounds.width - 24, 1), height: max(bounds.height - low, 1))
    }

    func start() {
        PadProbe.prepare()
        build()
        home = window ?? home
        read()
        pace(1.0 / 30)
    }

    private func stop() { timer?.invalidate(); timer = nil }

    private func pace(_ interval: TimeInterval) {
        if let t = timer, t.isValid, t.timeInterval == interval { return }
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        guard let window, window.isVisible, !isHidden, superview != nil else { stop(); return }
        home = window
        let seen = window.occlusionState.contains(.visible)
        if seen { read() }
        pace(seen && readings.connected ? 1.0 / 30 : 0.5)
    }

    private func read() {
        // The pad's own report first; macOS's game controller layer only as a fallback.
        let controller = GCController.controllers().first { $0.extendedGamepad != nil }
        let attached = PadBattery.shared.attachedPads()
        if let pad = attached.first, let s = PadBattery.shared.state(forMAC: pad.mac) {
            readings.update(from: s, pad: pad)
        } else if let s = PadBattery.shared.latestState() {
            readings.update(from: s, pad: nil)
        } else if let c = controller {
            readings.update(from: c)
        } else {
            readings.connected = false
        }
        scene?.apply()
        let next = shown(controller, attached)
        if next != details.shown { withAnimation(next.connected == details.shown.connected ? Motion.fast : Motion.slow) { details.shown = next } }
    }

    // MARK: what the panel says

    private func shown(_ controller: GCController?, _ attached: [KnownPad]) -> TesterDetails.Shown {
        let r = readings
        guard r.connected else {
            // Same words as the Status row for the same state, from the same HID list.
            return .init(title: attached.isEmpty ? "No controller reaching the Mac"
                : "\(attached.map(\.mark).joined(separator: " and ")) connected, but macOS is not reading it")
        }
        var out = TesterDetails.Shown(connected: true, title: controller?.vendorName ?? "Stratos Xenon")
        // Never asks IOBluetooth from here: that call can block the main thread for good.
        if let pad = attached.first {
            let seen = PadProbe.latest.first { $0.pad.mark == pad.mark }
            out.title = "\(pad.mark) pad"
            out.note = pad.note
            out.facts.append(.init(name: "Address", value: pad.mac))
            if let name = seen?.name, !name.isEmpty { out.facts.append(.init(name: "Paired as", value: name)) }
            if let rssi = seen?.rssi, rssi != 127, rssi != 0 {
                out.facts.append(.init(name: "Signal", value: "\(rssi) dBm" + (rssi > -60 ? ", strong" : rssi > -75 ? ", fine" : ", weak")))
            }
            if let b = PadBattery.shared.reading(forMAC: pad.mac) {
                out.charge = Charge(percent: b.percent, charging: b.charging)
            } else if r.battery > 0 {
                out.charge = Charge(percent: Int(r.battery * 100), charging: false)
            } else {
                out.facts.append(.init(name: "Battery", value: "reading"))
            }
        } else {
            out.facts.append(.init(name: "Address", value: "not one of the registered pads"))
        }
        out.facts.append(.init(name: "Link", value: "Bluetooth, read by the game directly; Steam Input off"))
        out.facts.append(.init(name: "macOS sees", value: controller.map { "\($0.vendorName ?? "controller"), \($0.productCategory)" }
            ?? "not yet in the game controller layer; Factorio needs that, Stardew and Undertale do not"))
        out.facts.append(.init(name: "Layout", value: "DualShock 4: sticks, D-pad, four faces, L1 L2 R1 R2, Share, Options, PS, touchpad"))

        out.done = r.seen.subtracting(["L2", "R2"])
        if r.leftTriggerMax > 0.95 { out.done.insert("L2") }
        if r.rightTriggerMax > 0.95 { out.done.insert("R2") }
        if r.leftStickMaxMag > 0.9 { out.done.insert("leftStick") }
        if r.rightStickMaxMag > 0.9 { out.done.insert("rightStick") }

        out.sticks = [("Left", r.leftRestMin), ("Right", r.rightRestMin)].filter { $0.1 > 0.08 }.map { "\($0.0) drifts \(Int(($0.1 * 100).rounded()))%" }
        out.triggers = [("L2", r.leftTriggerMax), ("R2", r.rightTriggerMax)].filter { $0.1 > 0.3 && $0.1 < 0.95 }.map { "\($0.0) reaches \(Int(($0.1 * 100).rounded()))%" }
        return out
    }
}

/// What the tester's panel shows, set only when it changes.
final class TesterDetails: ObservableObject {
    struct Fact: Equatable, Identifiable { let name: String, value: String; var id: String { name } }
    struct Shown: Equatable {
        var connected = false
        var title = "Reading the pad"
        var note: String?
        var charge: Charge?
        var facts: [Fact] = []
        var done = Set<String>()
        /// What is wrong with a stick that never rests at centre, or a trigger that stops short.
        var sticks: [String] = [], triggers: [String] = []

        /// Said on the line it is about, so nothing moves when it comes or goes.
        func fault(_ t: Try) -> (short: String, full: String)? {
            if t.keys.contains("leftStick"), !sticks.isEmpty { return (sticks.joined(separator: ", "), "A stick never rests at centre: " + sticks.joined(separator: ", ")) }
            if t.keys.contains("L2"), !triggers.isEmpty { return (triggers.joined(separator: ", "), "A trigger has not gone all the way: " + triggers.joined(separator: ", ")) }
            return nil
        }
    }
    struct Try: Identifiable { let title: String, keys: [String]; var id: String { title } }

    static let tries = [
        Try(title: "Face buttons", keys: ["triangle", "circle", "cross", "square"]), Try(title: "D-pad", keys: ["up", "left", "down", "right"]),
        Try(title: "Shoulders", keys: ["L1", "R1"]), Try(title: "Triggers, all the way", keys: ["L2", "R2"]),
        Try(title: "Sticks, to the edge", keys: ["leftStick", "rightStick"]), Try(title: "Stick clicks", keys: ["L3", "R3"]),
        Try(title: "Small buttons", keys: ["share", "options"]), Try(title: "Touchpad, clicked", keys: ["touchpad"]),
        Try(title: "PS, once (may pause a game)", keys: ["ps"]),
    ]

    @Published var shown = Shown()
    /// The part of the 3D pad under the pointer; its key lights in the list.
    @Published var pointed: String?
    /// The line of the list, or the step, under the pointer.
    @Published var over: String?
    var onReset: () -> Void = {}
    var onHint: (Set<String>) -> Void = { _ in }
    var onHeight: (CGFloat) -> Void = { _ in }

    /// Points at a line: its controls light on the model. A stick is one part there.
    func point(at id: String?, _ keys: [String]) {
        over = id
        onHint(Set(keys.map { ["leftStick": "L3", "rightStick": "R3"][$0] ?? $0 }))
    }
}

struct TesterPanel: View {
    @ObservedObject var details: TesterDetails
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        let s = details.shown
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if s.connected { connected(s) } else { missing(s) }
                HStack {
                    if s.connected {
                        Button { details.onReset() } label: {
                            Label("Start over", systemImage: "arrow.counterclockwise").padding(.horizontal, 8).padding(.vertical, 4)
                        }
                        .buttonStyle(SoftButton())
                    }
                    Spacer()
                    Text("drag to orbit, scroll to zoom, double-click to re-centre").foregroundStyle(.tertiary)
                }
                .font(.system(size: prefs.size(11)))
            }
            .padding(.horizontal, 26).padding(.top, 4).padding(.bottom, 14)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
            .background(GeometryReader { g in
                Color.clear.onAppear { details.onHeight(g.size.height) }.onChange(of: g.size.height) { _, h in details.onHeight(h) }
            })
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    // MARK: no pad

    @ViewBuilder private func missing(_ s: TesterDetails.Shown) -> some View {
        Text(s.title).font(.system(size: prefs.size(16), weight: .semibold)).frame(maxWidth: .infinity)
        HStack(alignment: .top, spacing: 10) {
            step("once", "Press", ["ps"], "once", "The light bar blinks, then stays lit.")
            step("hold", "Hold", ["share", "ps"], "together", "If it blinks and drops. Let go when it blinks fast.")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func step(_ id: String, _ before: String, _ keys: [String], _ after: String, _ why: String) -> some View {
        let over = details.over == id
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text(before)
                ForEach(keys, id: \.self) { KeyCap(key: $0, lit: over || details.pointed == $0, size: prefs.size(12)) }
                Text(after)
            }
            .font(.system(size: prefs.size(14), weight: .semibold))
            Text(why).font(.system(size: prefs.size(12))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(over ? 0.11 : 0.05)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(over ? 0.28 : 0.09)))
        .animation(Motion.fast, value: over)
        .onHover { inside in if inside { details.point(at: id, keys) } else if details.over == id { details.point(at: nil, []) } }
    }

    // MARK: a pad

    @ViewBuilder private func connected(_ s: TesterDetails.Shown) -> some View {
        HStack(spacing: 8) {
            Text(s.title).font(.system(size: prefs.size(16), weight: .semibold))
            if let n = s.note { Text(n).font(.system(size: prefs.size(12))).foregroundStyle(.secondary) }
            Spacer()
            if let c = s.charge {
                if c.percent < 20, !c.charging { Text("Charge the pad").font(.system(size: prefs.size(12), weight: .medium)).foregroundStyle(.orange) }
                BatteryView(charge: c, height: prefs.size(18))
            }
        }
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 2) {
            ForEach(TesterDetails.tries) { line($0, s.done, s.fault($0)) }
        }
        .padding(.horizontal, -8)
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 3) {
            ForEach(s.facts) { f in
                GridRow {
                    Text(f.name).foregroundStyle(.tertiary).gridColumnAlignment(.trailing)
                    Text(f.value).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(.system(size: prefs.size(11)))
    }

    private func line(_ t: TesterDetails.Try, _ done: Set<String>, _ fault: (short: String, full: String)?) -> some View {
        let all = t.keys.allSatisfy(done.contains), over = details.over == t.id
        return HStack(spacing: 4) {
            Image(systemName: fault != nil ? "exclamationmark.triangle.fill" : all ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(fault != nil ? .orange : all ? .green : .secondary)
                .frame(width: prefs.size(18))
            Text(fault?.short ?? t.title).foregroundStyle(fault != nil ? .orange : all ? .secondary : .primary).lineLimit(1).minimumScaleFactor(0.75)
                .help(fault?.full ?? "")
            Spacer(minLength: 4)
            ForEach(t.keys, id: \.self) { KeyCap(key: $0, on: done.contains($0), lit: over || details.pointed == $0, size: prefs.size(10)) }
        }
        .font(.system(size: prefs.size(12)))
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(over ? 0.08 : 0)))
        .animation(Motion.fast, value: over)
        .contentShape(Rectangle())
        .onHover { inside in if inside { details.point(at: t.id, t.keys.filter { !done.contains($0) }) } else if details.over == t.id { details.point(at: nil, []) } }
    }
}
