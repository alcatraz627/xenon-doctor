import AppKit

/// Owns the menu bar item. `openOnLaunch` lets `--guide` and `--tester` bring a window up
/// straight away, which is how the windows get screenshotted without clicking the menu.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?
    var openOnLaunch: String?
    var frameOnLaunch: NSSize?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Trace.log("didFinishLaunching openOnLaunch=\(openOnLaunch ?? "nil")")
        Pin.heal()
        PadProbe.prepare()
        KeyMapper.shared.start()
        statusItem = StatusItemController()
        AppMenu.install(appName: "Xenon Doctor")
        Trace.log("status item built")
        if let which = openOnLaunch { statusItem?.open(which) }
        if let size = frameOnLaunch { statusItem?.resizeWindow(to: size) }
    }

    /// Opening the app again, from the Dock or Finder, shows the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { statusItem?.open("status") }
        return true
    }
}
