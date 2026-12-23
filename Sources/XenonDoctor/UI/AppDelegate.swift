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
        SingleInstance.whenAsked(id: Xenon.id) { [weak self] in self?.statusItem?.open("status") }
    }

    @objc func openSettings() { statusItem?.openSettings() }

    /// Opening the app again, from the Dock or Finder, shows the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { statusItem?.open("status") }
        return true
    }
}
