import AppKit
import ClaudeMacKit

/// Owns the menu bar item. `openOnLaunch` lets `--window`, `--settings` and the other
/// launch flags bring a surface up straight away, which is how they get screenshotted.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?
    var openOnLaunch: String?
    var frameOnLaunch: NSSize?
    var launchRepairs = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        Trace.log("didFinishLaunching openOnLaunch=\(openOnLaunch ?? "nil") repairs=\(launchRepairs)")
        if launchRepairs {
            Pin.heal()
            KeyMapper.shared.start()
        }
        PadProbe.prepare()
        statusItem = StatusItemController()
        AppMenu.install(appName: "Xenon Doctor", settings: (self, #selector(openSettings)))
        Trace.log("status item built")
        if let which = openOnLaunch { statusItem?.open(which) }
        if let size = frameOnLaunch { statusItem?.resizeWindow(to: size) }
        // A second copy, launched from Finder or Spotlight, asks this one to show itself.
        DistributedNotificationCenter.default().addObserver(forName: SingleInstance.showNotice, object: nil, queue: .main) { [weak self] _ in
            self?.statusItem?.open("status")
        }
    }

    @objc func openSettings() { statusItem?.openSettings() }

    /// Opening the app again, from the Dock or Finder, shows the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { statusItem?.open("status") }
        return true
    }
}

/// Only one copy may run: two would each drive the pad, Steam's settings and the key mapper.
enum SingleInstance {
    static let showNotice = Notification.Name("com.xenondoctor.show")
    private static var fd: Int32 = -1

    /// Takes the lock, or returns false when another copy holds it. A lock file that
    /// cannot be opened at all lets the app run rather than refusing to start.
    static func claim() -> Bool {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/XenonDoctor")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fd = open(dir.appendingPathComponent("app.lock").path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return true }
        return flock(fd, LOCK_EX | LOCK_NB) == 0
    }
}
