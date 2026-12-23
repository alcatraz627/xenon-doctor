import Foundation
import IOBluetooth
import GameController

/// Which known pad is connected, and whether macOS's game controller layer sees it as a
/// DualShock. "Connected" is answered by the HID layer (the device list every game reads
/// through, by the pad's serial, which is its Bluetooth address); the Bluetooth stack is
/// only asked when no pad is attached, to say whether one is paired. The tester reads the
/// same two lists, so the two tabs cannot disagree about whether a pad is there.
struct PadProbe: Probe {
    let link = Link.pad
    static let pairingHint = "Hold Share and PS together until the light bar blinks fast, then let go."
    static let pairingBrief = "Hold Share + PS until it blinks fast"

    struct Seen {
        let pad: KnownPad
        let connected: Bool
        let name: String
        let rssi: Int
    }

    /// The last reading, for the tester's device card. Written here, read on the main
    /// thread; the card never asks IOBluetooth itself, because that call can block for good.
    private static var latestLock = NSLock()
    private static var latestSeen: [Seen] = []
    static var latest: [Seen] {
        latestLock.lock(); defer { latestLock.unlock() }
        return latestSeen
    }

    private static func remember(_ seen: [Seen]) {
        latestLock.lock()
        latestSeen = seen
        latestLock.unlock()
    }

    /// Starts the two listeners this probe and the tester share. Must run on the main
    /// thread once, before any read: GameController and the HID manager deliver on the
    /// main run loop, and starting discovery from a worker thread left the list empty on
    /// the main thread while a worker saw the pad, which is how the two tabs disagreed.
    static func prepare() {
        listeningLock.lock()
        if listeningSince == nil { listeningSince = Date() }
        listeningLock.unlock()
        PadBattery.shared.start()
        // No wireless discovery scan: a paired pad reaches GameController on its own, and
        // an inquiry scan degrades every Bluetooth link while it runs, which read as input
        // lag in the games. Versions up to 0.3.2 scanned every five seconds.
    }

    /// Paired known pads from the Bluetooth stack. Only called when no pad is attached. Nil
    /// when macOS gives no list at all, which it does both when nothing is paired and when
    /// its Bluetooth service has not come up.
    func pairedKnownPads() -> [Seen]? {
        guard let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return nil }
        var out: [Seen] = []
        for d in devices {
            guard let addr = d.addressString, let pad = Pads.pad(forMAC: addr) else { continue }
            if out.contains(where: { $0.pad.mark == pad.mark }) { continue }
            let connected = d.isConnected()
            out.append(Seen(pad: pad, connected: connected, name: d.name ?? "", rssi: connected ? Int(d.rawRSSI()) : 127))
        }
        return out
    }

    /// A controller this Mac knows and the list does not.
    struct Stranger: Equatable, Identifiable {
        let name: String, mac: String
        var id: String { mac }
    }

    /// The controllers this Mac has paired, or has on now, that are not in the list. Nil when
    /// macOS will not say. Can wait on Bluetooth for good, so never called on the main thread.
    static func strangers() -> [Stranger]? {
        var out = PadBattery.shared.attachedStrangers().map { Stranger(name: "Stratos Xenon", mac: KnownPad.colons($0)) }
        guard !RadioProbe.permissionUndecided, !RadioProbe.permissionDenied, let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return out.isEmpty ? nil : out }
        for d in paired {
            // Bluetooth's own word for what a device is: 5 is an input device, and of those 1 is a joystick and 2 a gamepad.
            guard let mac = d.addressString, Pads.pad(forMAC: mac) == nil, d.deviceClassMajor == 5, [1, 2].contains(d.deviceClassMinor & 0x0F),
                  !out.contains(where: { KnownPad.bare($0.mac) == KnownPad.bare(mac) }) else { continue }
            out.append(Stranger(name: d.name ?? "Controller", mac: KnownPad.colons(KnownPad.bare(mac))))
        }
        return out
    }

    static func isDualShock(_ c: GCController) -> Bool {
        c.productCategory.contains("DualShock") || c.extendedGamepad is GCDualShockGamepad
    }

    /// The pads that are on, each with its charge from its own report. `controller` answers for a
    /// pad that has not said, and only when there is one: macOS does not say which pad it is.
    static func on(_ pads: [KnownPad], controller: GCController? = nil) -> [PadOn] {
        pads.map { pad in
            if let r = PadBattery.shared.reading(forMAC: pad.mac) {
                return PadOn(mark: pad.mark, charge: Charge(percent: r.percent, charging: r.charging))
            }
            guard pads.count == 1, let level = controller?.battery?.batteryLevel, level > 0 else { return PadOn(mark: pad.mark) }
            return PadOn(mark: pad.mark, charge: Charge(percent: Int(level * 100), charging: false))
        }
    }

    /// When the listeners started. Only the first seconds after it need a wait: once the
    /// listeners have run that long, an empty list means no pad, not a list still filling.
    private static var listeningSince: Date?
    private static let listeningLock = NSLock()

    /// How much of a warm-up window is still left, from now.
    static func warmupLeft(_ window: TimeInterval, now: Date = Date()) -> TimeInterval {
        listeningLock.lock(); defer { listeningLock.unlock() }
        guard let since = listeningSince else { return window }
        return max(0, window - now.timeIntervalSince(since))
    }

    /// The pads attached at the HID layer and the controllers GameController lists. A cold
    /// process (the --status command, or the app's first read) is given a moment for both
    /// to fill; a process that has been listening longer answers at once. Before this, a
    /// Mac with no pad on waited the full 2.5 s on every read, which was the Status tab's wait.
    static func attachedNow(wait: TimeInterval = 2.5) -> (pads: [KnownPad], any: Bool, gc: [GCController]) {
        let deadline = Date().addingTimeInterval(warmupLeft(wait))
        while Date() < deadline {
            if PadBattery.shared.anyAttached || !GCController.controllers().isEmpty { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        // The game controller layer can trail the HID layer by several seconds on a cold
        // process; give it that long before calling the pad unread. In a warm app the
        // GameController connect notification re-reads the row when it catches up.
        let gcDeadline = Date().addingTimeInterval(warmupLeft(wait * 2))
        while PadBattery.shared.anyAttached && GCController.controllers().isEmpty && Date() < gcDeadline {
            Thread.sleep(forTimeInterval: 0.25)
        }
        return (PadBattery.shared.attachedPads(), PadBattery.shared.anyAttached, GCController.controllers())
    }

    /// The row while at least one known pad is attached.
    static func row(_ pads: [KnownPad], _ gc: [GCController]) -> LinkState {
        let dualShocks = gc.filter { PadProbe.isDualShock($0) }
        let on = PadProbe.on(pads, controller: dualShocks.first)
        let marks = pads.map { $0.mark }.joined(separator: " and ")
        PadProbe.remember(pads.map { Seen(pad: $0, connected: true, name: gc.first?.vendorName ?? "", rssi: 127) })
        if dualShocks.isEmpty, let other = gc.first {
            let kind = other.productCategory.isEmpty ? "another kind of controller" : "a \(other.productCategory)"
            return LinkState(.pad, ok: false, detail: "\(marks) connected in the wrong mode, seen as \(kind)",
                             hint: "Turn the pad off (hold PS for ten seconds), then hold Share and PS together until the light bar blinks fast. That puts it back in PS4 mode.",
                             brief: "Wrong mode: turn off, then Share + PS", pads: on, step: "put the pad in PS4 mode")
        }
        if dualShocks.isEmpty {
            // The pad's reports reach this app, so Stardew and Undertale are fine; only
            // Factorio reads through the layer that has not picked the pad up.
            // Reconnect only asks pads that are off, so it is not offered here.
            return LinkState(.pad, ok: false, detail: "\(marks) connected, not recognised yet",
                             hint: "The pad reaches the Mac (the tester works), but the layer Factorio reads through has not noticed it. Turn the pad off (hold PS for ten seconds), then press PS once. Stardew and Undertale are unaffected.",
                             brief: "Factorio misses it: hold PS 10 s, then press PS", pads: on, step: "turn the pad off and on")
        }
        var detail = "\(marks) connected"
        if on.count == 1, let charge = on[0].charge { detail += ", \(charge.words)" }
        if pads.count > 1 {
            return LinkState(.pad, ok: true, detail: detail,
                             hint: "Two pads are on. The game listens to the first one; if the wrong pad is in charge, hold PS on the other for ten seconds to turn it off.",
                             brief: "Two pads on; the game takes the first", pads: on)
        }
        return LinkState(.pad, ok: true, detail: detail, pads: on)
    }

    func read() -> LinkState {
        let now = PadProbe.attachedNow()
        if !now.pads.isEmpty { ReconnectPad.answered(); return PadProbe.row(now.pads, now.gc) }

        if now.any || !now.gc.isEmpty {
            // Something with this pad's ids is attached, but it is not in the registry.
            PadProbe.remember([])
            return LinkState(.pad, ok: false, detail: "a new pad is connected", repair: .addPad,
                             hint: "It is not in the list yet. Give it a mark in Settings.", brief: "Not in the list; give it a mark")
        }

        // Nothing attached: ask the Bluetooth stack whether a pad is at least paired. Not
        // before the person has allowed Bluetooth; the call would block behind the prompt.
        if RadioProbe.permissionUndecided {
            PadProbe.remember([])
            return LinkState(.pad, ok: false, detail: "waiting for you to allow Bluetooth", brief: "Click Allow in the Bluetooth dialog", step: "allow Bluetooth")
        }
        let list = pairedKnownPads(), paired = list ?? []
        PadProbe.remember(paired)
        if paired.isEmpty {
            if list != nil, let other = PadProbe.strangers()?.first { return PadProbe.unlisted(other) }
            return PadProbe.nonePaired(listed: list != nil)
        }
        let marks = paired.map { $0.pad.mark }.joined(separator: " and ")
        return LinkState(.pad, ok: false, detail: "\(marks) paired, not connected",
                         repair: .reconnectPad,
                         hint: "Press PS once. If it blinks, connects, then drops: " + PadProbe.pairingHint,
                         brief: "Press PS. Blinks then drops? " + PadProbe.pairingBrief,
                         second: ReconnectPad.heldBack ? .init(repair: .restartBluetooth, note: OtherDevices.cost(OtherDevices.connected())) : nil,
                         step: "press PS on \(paired.count == 1 ? marks : "a pad")")
    }

    /// The row when the only controller paired is one the list does not have.
    static func unlisted(_ s: Stranger) -> LinkState {
        LinkState(.pad, ok: false, detail: "\(s.name) paired, not in the list", repair: .addPad,
                  hint: "If it is a Stratos Xenon, give it a mark in Settings. If not, pair one: " + pairingHint, brief: "Not in the list; give it a mark")
    }

    /// The row when no pad of the list is paired. Without a list from macOS that is not
    /// certain, and the row says so before it asks anyone to pair.
    static func nonePaired(listed: Bool) -> LinkState {
        listed ? LinkState(.pad, ok: false, detail: "no Stratos Xenon paired to this Mac", repair: .openBluetooth,
                           hint: "Pair it once: " + pairingHint, brief: "Pair it: " + pairingBrief)
            : LinkState(.pad, ok: false, detail: "Bluetooth lists no paired devices", repair: .openBluetooth,
                        hint: "If the pad was paired before, turn Bluetooth off and on. If not, pair it once: " + pairingHint,
                        brief: "Paired before? Turn Bluetooth off and on", step: "check Bluetooth settings")
    }
}
