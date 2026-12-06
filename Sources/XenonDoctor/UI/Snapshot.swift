import AppKit
import SwiftUI

/// `--snapshot <dir>` draws every surface to a PNG without showing a window or touching
/// launchd, Steam or the pad: the panel, the hover card, the Status tab and each Settings
/// page, for three chain states, in light and dark. Translucency does not show in a
/// drawn image; that part is checked on the real screen.
enum Snapshot {
    static func run(into dir: URL) -> Int32 {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let states: [(String, ChainSnapshot)] = [
            ("fixable", Chain.demoFixable),
            ("needsyou", Chain.demoNeedsYou),
            ("playing", Chain.demoPlaying),
        ]
        var written = 0
        var failed: [String] = []
        for (look, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            NSApp.appearance = NSAppearance(named: look)
            for (stateName, snap) in states {
                let model = XenonModel()
                model.snapshot = snap
                model.update = .upToDate
                model.lastUpdateCheck = Date().addingTimeInterval(-7200)
                let jobs: [(String, NSView)] = [
                    ("panel", host(PanelView(model: model))),
                    ("hover", host(HoverCard(model: model))),
                    ("status", DoctorWindow.statusView(snap, size: NSSize(width: 640, height: 640))),
                ]
                for (surface, view) in jobs {
                    let file = dir.appendingPathComponent("\(surface)-\(stateName)-\(name).png")
                    if write(view, to: file, appearance: look) { written += 1 } else { failed.append(file.lastPathComponent) }
                }
            }
            let model = XenonModel()
            model.update = .upToDate
            model.lastUpdateCheck = Date().addingTimeInterval(-7200)
            for page in SettingsWindow.Page.allCases {
                let view = host(SettingsWindow.view(model: model, page: page), size: NSSize(width: 660, height: 460))
                let file = dir.appendingPathComponent("settings-\(page.rawValue)-\(name).png")
                if write(view, to: file, appearance: look) { written += 1 } else { failed.append(file.lastPathComponent) }
            }
        }
        print("snapshot: \(written) images in \(dir.path)")
        if !failed.isEmpty { print("snapshot: FAIL could not draw \(failed.joined(separator: ", "))") }
        return failed.isEmpty ? 0 : 1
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
        let bounds = view.bounds
        guard bounds.width >= 20, bounds.height >= 20, let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return false }
        view.cacheDisplay(in: bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        do { try png.write(to: file) } catch { print("snapshot: could not write \(file.path): \(error)"); return false }
        return true
    }
}
