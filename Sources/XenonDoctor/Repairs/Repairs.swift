import Foundation
import AppKit
import IOBluetooth
import IOKit

/// Turn the radio on and wait for it.
struct PowerOnRadio: Repair {
    let kind = RepairKind.powerOnRadio
    func run() -> LinkState {
        btPowerSet(1)
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline && btPowerGet() != 1 { Thread.sleep(forTimeInterval: 0.2) }
        return RadioProbe().read()
    }
}

/// Ask each paired known pad to connect. A pad that is switched off cannot answer, and the
/// hint on the resulting state says what to press. Restarting Bluetooth can help a pad that
/// is on, but it drops everything else that uses it, so this does that only when nothing
/// else does. Otherwise the row offers it as a button of its own.
struct ReconnectPad: Repair {
    let kind = RepairKind.reconnectPad
    var connect: () -> Bool = ReconnectPad.ask
    var others: () -> [String]? = OtherDevices.connected
    var restart: () -> Void = RestartBluetooth.cycle

    /// True after a try that no pad answered and that left Bluetooth alone for the others' sake.
    private(set) static var heldBack = false
    /// A pad is on, so there is nothing left to offer.
    static func answered() { heldBack = false }

    static func ask() -> Bool {
        guard let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return false }
        var any = false
        for d in devices {
            guard let addr = d.addressString, Pads.pad(forMAC: addr) != nil, !d.isConnected() else { continue }
            if d.openConnection() == kIOReturnSuccess { any = true }
        }
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            if devices.contains(where: { $0.isConnected() && Pads.pad(forMAC: $0.addressString ?? "") != nil }) { return true }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return any
    }

    func attempt() {
        ReconnectPad.heldBack = false
        if connect() { return }
        guard others()?.isEmpty == true else { ReconnectPad.heldBack = true; return }
        restart()
        _ = connect()
    }

    func run() -> LinkState {
        attempt()
        return PadProbe().read()
    }
}

/// Power the radio off and on, then ask the pads again.
struct RestartBluetooth: Repair {
    let kind = RepairKind.restartBluetooth

    static func cycle() {
        btPowerSet(0)
        Thread.sleep(forTimeInterval: 2)
        btPowerSet(1)
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline && btPowerGet() != 1 { Thread.sleep(forTimeInterval: 0.2) }
    }

    func run() -> LinkState {
        ReconnectPad.answered()
        RestartBluetooth.cycle()
        _ = ReconnectPad.ask()
        return PadProbe().read()
    }
}

/// What else is using Bluetooth right now, by name: a mouse, a keyboard, headphones.
enum OtherDevices {
    /// Nil when macOS will not say, which is not the same as nothing.
    static func connected() -> [String]? {
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return nil }
        let on = paired.filter { $0.isConnected() && Pads.pad(forMAC: $0.addressString ?? "") == nil }
        var names = on.map { $0.name ?? "a device" }
        for name in lowEnergy(but: Set(on.compactMap { $0.addressString.map(KnownPad.bare) })) where !names.contains(name) { names.append(name) }
        return names
    }

    /// Mice and keyboards on Bluetooth Low Energy, which the list of paired devices can leave
    /// out. `but` is the addresses already counted, which can go by another name here.
    private static func lowEnergy(but counted: Set<String>) -> [String] {
        var found: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDDevice"), &found) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(found) }
        var out: [String] = []
        while case let device = IOIteratorNext(found), device != 0 {
            defer { IOObjectRelease(device) }
            func value(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(device, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            guard (value("Transport") as? String)?.hasPrefix("Bluetooth") == true else { continue }
            if value("VendorID") as? Int == Pads.vendorID, value("ProductID") as? Int == Pads.productID { continue }
            if let address = value("SerialNumber") as? String, counted.contains(KnownPad.bare(address)) { continue }
            out.append(value("Product") as? String ?? "a device")
        }
        return out
    }

    /// What restarting Bluetooth does to them, said beside its button.
    static func cost(_ names: [String]?) -> String {
        guard let names else { return "Drops every Bluetooth device for a few seconds" }
        guard !names.isEmpty else { return "Nothing else is using Bluetooth" }
        let shown = names.count > 3 ? Array(names.prefix(2)) + ["\(names.count - 2) more"] : names
        return "Drops \(shown.count > 1 ? shown.dropLast().joined(separator: ", ") + " and " + shown.last! : shown[0]) for a few seconds"
    }
}

/// Quit Steam gently, make sure its controller settings are in place, and start it again.
/// Never a kill signal.
struct RestartSteam: Repair {
    let kind = RepairKind.restartSteam

    // Steam replies "cancel" to the quit event and then shuts down on its own, taking
    // 20 to 40 seconds. So the reply is ignored and only the process going away counts.
    static func quitSteam(timeout: TimeInterval = 75) -> Bool {
        guard let app = SteamProbe.runningSteam() else { return true }
        app.terminate()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if SteamProbe.runningSteam() == nil { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return SteamProbe.runningSteam() == nil
    }

    static func launchSteam() {
        let env = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "USER": NSUserName(),
        ]
        Shell.run("/usr/bin/open", ["-a", "Steam"], environment: env)
    }

    func run() -> LinkState {
        guard RestartSteam.quitSteam() else {
            return LinkState(.steam, ok: false, detail: "Steam did not quit; close it from its menu, then try again", repair: .restartSteam)
        }
        if !Pin.check().isEmpty {
            do { try Pin.applyKeys() } catch { }
        }
        RestartSteam.launchSteam()
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline && SteamProbe.runningSteam() == nil { Thread.sleep(forTimeInterval: 0.5) }
        Thread.sleep(forTimeInterval: 3)
        return SteamProbe().read()
    }
}

/// Apply the pin: quit Steam if needed, write the keys, relaunch.
struct ApplyPin: Repair {
    let kind = RepairKind.applyPin
    func run() -> LinkState {
        let wasRunning = SteamProbe.runningSteam() != nil
        guard RestartSteam.quitSteam() else {
            return LinkState(.steam, ok: false, detail: "Steam did not quit; close it from its menu, then try again", repair: .applyPin)
        }
        do {
            try Pin.applyKeys()
        } catch {
            return LinkState(.steam, ok: false, detail: "Steam settings not saved", repair: .applyPin,
                             hint: "Xenon Doctor could not write Steam's settings. \(error.localizedDescription)",
                             brief: "Steam settings not saved; try again")
        }
        if wasRunning {
            RestartSteam.launchSteam()
            let deadline = Date().addingTimeInterval(30)
            while Date() < deadline && SteamProbe.runningSteam() == nil { Thread.sleep(forTimeInterval: 0.5) }
            Thread.sleep(forTimeInterval: 3)
        }
        return SteamProbe().read()
    }
}

/// Clear the old login-session block that hides the pad from SDL games.
struct ClearPadBlock: Repair {
    let kind = RepairKind.clearPadBlock
    func run() -> LinkState {
        Pin.heal()
        return GameProbe(game: .stardew).read()
    }
}

/// Ask the game to quit and wait for it, then launch it again through Steam.
/// Never a kill signal while a window is up.
struct RelaunchGame: Repair {
    let game: Game
    var kind: RepairKind { game.relaunch }

    /// Asks the game to quit and waits; false when it is still up after the wait.
    static func quit(_ game: Game, timeout: TimeInterval = 20) -> Bool {
        guard let app = GameProbe.runningGame(game) else { return true }
        app.terminate()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline && GameProbe.runningGame(game) != nil { Thread.sleep(forTimeInterval: 0.5) }
        return GameProbe.runningGame(game) == nil
    }

    static func launch(_ game: Game, wait: TimeInterval = 30) {
        Shell.run("/usr/bin/open", ["steam://rungameid/\(game.steamAppID)"],
                  environment: ["PATH": "/usr/bin:/bin", "HOME": FileManager.default.homeDirectoryForCurrentUser.path])
        let deadline = Date().addingTimeInterval(wait)
        while Date() < deadline && GameProbe.runningGame(game) == nil { Thread.sleep(forTimeInterval: 0.5) }
    }

    func run() -> LinkState {
        guard RelaunchGame.quit(game) else {
            return LinkState(game.link, ok: false, detail: "the game did not quit; save and exit from its menu", repair: kind)
        }
        RelaunchGame.launch(game)
        return GameProbe(game: game).read()
    }
}

/// Set Factorio's input method to game controller. Factorio rewrites its config when it
/// quits, so a running Factorio is asked to quit first (it offers to save), then relaunched.
struct EnableFactorioPad: Repair {
    let kind = RepairKind.enableFactorioPad
    func run() -> LinkState {
        let wasRunning = GameProbe.runningGame(.factorio) != nil
        guard RelaunchGame.quit(.factorio) else {
            return LinkState(.factorio, ok: false, detail: "Factorio did not quit; save and exit from its menu, then try again", repair: kind)
        }
        do {
            try FactorioConfig.enableController()
        } catch {
            return LinkState(.factorio, ok: false, detail: "Factorio setting not saved", repair: kind,
                             hint: "Xenon Doctor could not write Factorio's config. \(error.localizedDescription)",
                             brief: "Factorio setting not saved; try again")
        }
        if wasRunning { RelaunchGame.launch(.factorio) }
        return GameProbe(game: .factorio).read()
    }
}

/// Open the one place where a person has to finish the job: a privacy pane, a download
/// page, a Steam store page. Reads the link again after a moment so the row can update
/// the instant the person comes back.
struct GoThere: Repair {
    let kind: RepairKind

    var url: URL {
        switch kind {
        case .openBluetooth:
            return URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!
        case .openBluetoothPrivacy:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!
        case .openAccessibility:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        case .installSteam:
            return URL(string: "https://store.steampowered.com/about/")!
        default:
            let id = Game.forInstall(kind)?.steamAppID ?? Game.stardew.steamAppID
            return URL(string: "steam://install/\(id)")!
        }
    }

    func run() -> LinkState {
        if kind == .openAccessibility {
            KeyMapper.requestTrust()
        } else if kind != .addPad {   // the app opens its own Settings for that one
            NSWorkspace.shared.open(url)
        }
        Thread.sleep(forTimeInterval: 1.5)
        switch kind {
        case .openBluetooth, .addPad: return PadProbe().read()
        case .openBluetoothPrivacy: return RadioProbe().read()
        case .openAccessibility: return GameProbe(game: .undertale).read()
        case .installSteam: return SteamProbe().read()
        default: return GameProbe(game: Game.forInstall(kind) ?? .stardew).read()
        }
    }
}

enum Repairs {
    static func make(_ kind: RepairKind) -> Repair {
        switch kind {
        case .powerOnRadio: return PowerOnRadio()
        case .reconnectPad: return ReconnectPad()
        case .restartBluetooth: return RestartBluetooth()
        case .restartSteam: return RestartSteam()
        case .applyPin: return ApplyPin()
        case .clearPadBlock: return ClearPadBlock()
        case .relaunchGame, .relaunchFactorio, .relaunchUndertale: return RelaunchGame(game: Game.forRelaunch(kind) ?? .stardew)
        case .enableFactorioPad: return EnableFactorioPad()
        case .openBluetooth, .addPad, .openBluetoothPrivacy, .openAccessibility, .installSteam, .installGame, .installFactorio, .installUndertale: return GoThere(kind: kind)
        }
    }

    /// Runs one repair, then reads the whole chain again. A repair is judged by the chain
    /// after it, never by its own report: the row it touched may be fine while the fix
    /// broke or exposed another, and only the full re-read shows that.
    static func runAndReread(_ kind: RepairKind) -> (repaired: LinkState, chain: ChainSnapshot) {
        let own = make(kind).run()
        let chain = Chain.standard().snapshot(fresh: true)
        return (own, chain)
    }
}
