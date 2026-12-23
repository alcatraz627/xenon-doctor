import AppKit
import SwiftUI

/// `--measure SURFACE SECONDS [--pad]` runs one surface the way the app does and prints
/// what it cost: processor time, wake-ups and memory. The window is on screen, so macOS
/// draws it, but all but invisible, and it never takes a click, a key or the front.
/// `--pad` feeds the tester and the map a made-up pad whose sticks move all the time.
enum Measure {
    private static var keep: [Any] = []

    static func run(_ surface: String, seconds: Double, pad: Bool) {
        (RadioProbe.mayAsk, GameProbe.mayHeal) = (false, false)
        let model = XenonModel()
        if pad { Pads.standIn() }
        let size = NSSize(width: 640, height: 640)
        let status = StatusPane()
        let content: NSView
        switch surface {
        case "status": content = status.scrollView()
        case "tester", "closed": let t = TesterPane(); content = t; keep.append({ t.start() })
        case "map": let m = MapPane(); content = m; keep.append({ m.start() })
        case "guide": content = GuideWindow.scrollView()
        case "mascot":
            // The guide scrolled to its end, where the mascot turns.
            let guide = GuideWindow.scrollView()
            content = guide
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { guide.documentView?.scroll(NSPoint(x: 0, y: 1e5)) }
        case "panel": content = NSHostingView(rootView: PanelView(model: model))
        default: print("usage: --measure status|tester|closed|map|guide|mascot|panel SECONDS [--pad]"); exit(2)
        }
        let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.level = .floating
        w.alphaValue = 0.01
        w.ignoresMouseEvents = true
        content.frame = NSRect(origin: .zero, size: size)
        w.contentView = content
        PadProbe.prepare()
        w.orderFrontRegardless()
        (keep.first as? () -> Void)?()

        // The same read, at the same pace, as the menu bar item runs with a window open or closed.
        func read() {
            DispatchQueue.global(qos: .userInitiated).async {
                let snap = Chain.standard().snapshot()
                DispatchQueue.main.async { model.snapshot = snap; status.update(snap, busy: nil) }
            }
        }
        read()
        let reads = StatusItemController.readTimer(looking: true, read)
        if surface == "closed" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                w.close()
                reads.invalidate()
                _ = StatusItemController.readTimer(looking: false, read)
            }
        }
        if pad {
            let start = Date()
            let feed = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in
                let t = Float(Date().timeIntervalSince(start))
                var s = PadBattery.State()
                (s.leftX, s.leftY, s.rightTrigger) = (sin(t), cos(t), abs(sin(t)))
                s.buttons = Int(t) % 2 == 0 ? ["cross", "up"] : []
                PadBattery.shared.rehearse(s, pad: Pads.known[0])
            }
            RunLoop.main.add(feed, forMode: .common)
        }
        // Three seconds to settle, then the window that is measured.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            let a = usage()
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                let b = usage()
                print(String(format: "%@%@: %.2f%% of a core, %.1f wake-ups a second, %.0f MB, peak %.0f MB, on screen %@",
                             surface, pad ? " with a pad" : "", (b.cpu - a.cpu) / seconds * 100, (b.wakes - a.wakes) / seconds,
                             b.memory, b.peak, w.occlusionState.contains(.visible) ? "yes" : "NO"))
                if let m = SpinningImageView.last { print("  mascot \(m.turning ? "turning" : "still")") }
                exit(0)
            }
        }
    }

    private static func usage() -> (cpu: Double, wakes: Double, memory: Double, peak: Double) {
        var r = rusage(), info = rusage_info_v4()
        getrusage(RUSAGE_SELF, &r)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        func s(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
        return (s(r.ru_utime) + s(r.ru_stime), Double(info.ri_pkg_idle_wkups + info.ri_interrupt_wkups),
                Double(info.ri_phys_footprint) / 1_048_576, Double(info.ri_lifetime_max_phys_footprint) / 1_048_576)
    }
}
