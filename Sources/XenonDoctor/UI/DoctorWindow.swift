import AppKit
import ClaudeMacKit

/// The one window: four tabs. Status mirrors the menu with room for the full hints and
/// the same buttons, Tester is the live pad schematic, Controller map is what each
/// control does per game, Guide is the Stratos Xenon guide.
/// The menu stays the fast path; this is where a person reads when something is wrong.
final class DoctorWindow: NSObject, NSTabViewDelegate, NSWindowDelegate {
    enum Tab: Int { case status = 0, tester = 1, map = 2, guide = 3 }

    /// Every way of reaching a tab lands here, mouse clicks included. The tester and the
    /// map poll only while shown, so the one that stops itself when hidden must be
    /// restarted from the tab view's own callback, not only from the menu and Cmd keys.
    func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        guard let item = item, let tab = Tab(rawValue: tabView.indexOfTabViewItem(item)) else { return }
        started(tab)
    }

    private var window: NSWindow?
    fileprivate var tabs: NSTabView?
    private var picker: NSSegmentedControl?
    /// Told when the window opens or closes, so the read timer can change pace.
    var onVisibilityChange: (() -> Void)?
    private let status = StatusPane()
    fileprivate let tester = TesterPane()
    fileprivate let map = MapPane()

    /// Called with the repair a Status-tab button asks for; the menu controller runs it.
    var onRepair: ((RepairKind) -> Void)? {
        get { status.onRepair }
        set { status.onRepair = newValue }
    }
    var onCheckNow: (() -> Void)? {
        get { status.onCheckNow }
        set { status.onCheckNow = newValue }
    }

    var isVisible: Bool { window?.isVisible ?? false }

    func resize(to size: NSSize) {
        guard let w = window else { return }
        w.setContentSize(size)
        GuideWindow.center(w)
    }

    func update(_ snap: ChainSnapshot?, busy: RepairKind?, arrived: [Link: LinkState] = [:], checking: Bool = false) {
        status.update(snap, busy: busy, arrived: arrived, checking: checking)
    }

    func show(_ tab: Tab) {
        Trace.log("show \(tab) window=\(window == nil ? "nil" : "built")")
        if window == nil { build() }
        Trace.log("built; tabs=\(tabs?.numberOfTabViewItems ?? -1)")
        select(tab.rawValue)
        started(tab)
        GuideWindow.center(window!)
        // While the window is open the app is in the Dock and the app switchers.
        MainActor.assumeIsolated { DockPresence.windowOpened() }
        window?.makeKeyAndOrderFront(nil)
        onVisibilityChange?()
        Trace.log("ordered front; visible=\(window?.isVisible ?? false) frame=\(window?.frame ?? .zero) selected=\(tabs?.selectedTabViewItem?.label ?? "none")")
    }

    /// Shows one tab and keeps the segmented control in step with it.
    fileprivate func select(_ i: Int) {
        tabs?.selectTabViewItem(at: i)
        picker?.selectedSegment = i
    }

    @objc private func picked(_ sender: NSSegmentedControl) {
        select(sender.selectedSegment)
        if let t = Tab(rawValue: sender.selectedSegment) { started(t) }
    }

    func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated { DockPresence.windowClosed() }
        DispatchQueue.main.async { self.onVisibilityChange?() }
    }

    /// Cycles tabs from the keyboard: Ctrl-Tab forward, Ctrl-Shift-Tab back.
    func step(_ delta: Int) {
        guard let tv = tabs else { return }
        let n = tv.numberOfTabViewItems
        let cur = tv.indexOfTabViewItem(tv.selectedTabViewItem ?? tv.tabViewItem(at: 0))
        let next = ((cur + delta) % n + n) % n
        select(next)
        if let t = Tab(rawValue: next) { started(t) }
    }

    /// The tabs that poll the pad start their timers when shown; each stops itself when hidden.
    fileprivate func started(_ tab: Tab) {
        if tab == .tester { tester.start() }
        if tab == .map { map.start() }
    }

    func showMap(for game: Game) {
        show(.map)
        map.select(game)
    }

    private func build() {
        let w = DoctorPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 640),
                            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                            backing: .buffered, defer: false)
        w.owner = self
        w.delegate = self
        w.title = "Xenon Doctor"
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 560, height: 480)
        MainActor.assumeIsolated { DockPresence.decorate(w) }
        w.contentView = DoctorWindow.content(tabs: makeTabs(), owner: self)
        window = w
    }

    /// The layers: a translucent backdrop under a see-through title bar, the tab picker
    /// on it, and the tab's own content (solid cards on Status) below.
    private static func content(tabs tv: NSTabView, owner: DoctorWindow?) -> NSView {
        let backdrop = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 640, height: 640))
        backdrop.material = .underWindowBackground
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        let seg = NSSegmentedControl(labels: ["Status", "Button tester", "Controller map", "Controller guide"],
                                     trackingMode: .selectOne, target: owner, action: #selector(picked(_:)))
        seg.selectedSegment = 0
        seg.translatesAutoresizingMaskIntoConstraints = false
        tv.translatesAutoresizingMaskIntoConstraints = false
        backdrop.addSubview(seg)
        backdrop.addSubview(tv)
        NSLayoutConstraint.activate([
            seg.topAnchor.constraint(equalTo: backdrop.topAnchor, constant: 36),
            seg.centerXAnchor.constraint(equalTo: backdrop.centerXAnchor),
            tv.topAnchor.constraint(equalTo: seg.bottomAnchor, constant: 10),
            tv.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            tv.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            tv.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor),
        ])
        owner?.picker = seg
        return backdrop
    }

    private func makeTabs() -> NSTabView {
        let tv = NSTabView(frame: NSRect(x: 0, y: 0, width: 640, height: 640))
        tv.tabViewType = .noTabsNoBorder
        tv.drawsBackground = false
        tv.delegate = self

        let statusItem = NSTabViewItem(identifier: "status")
        statusItem.label = "Status"
        statusItem.view = status.scrollView()
        tv.addTabViewItem(statusItem)

        let testerItem = NSTabViewItem(identifier: "tester")
        testerItem.label = "Button tester"
        testerItem.view = tester
        tv.addTabViewItem(testerItem)

        let mapItem = NSTabViewItem(identifier: "map")
        mapItem.label = "Controller map"
        mapItem.view = map
        tv.addTabViewItem(mapItem)

        let guideItem = NSTabViewItem(identifier: "guide")
        guideItem.label = "Controller guide"
        guideItem.view = GuideWindow.scrollView()
        tv.addTabViewItem(guideItem)

        tabs = tv
        return tv
    }

    /// The Status tab alone at a given size, drawn from a snapshot, for `--snapshot`.
    static func statusView(_ snap: ChainSnapshot?, size: NSSize, busy: RepairKind? = nil,
                           arrived: [Link: LinkState] = [:], checking: Bool = false) -> NSView {
        let pane = StatusPane()
        let tv = NSTabView(frame: NSRect(origin: .zero, size: size))
        tv.tabViewType = .noTabsNoBorder
        tv.drawsBackground = false
        let item = NSTabViewItem(identifier: "status")
        item.view = pane.scrollView()
        tv.addTabViewItem(item)
        let root = content(tabs: tv, owner: nil)
        root.frame = NSRect(origin: .zero, size: size)
        pane.update(snap, busy: busy, arrived: arrived, checking: checking)
        root.layoutSubtreeIfNeeded()
        objc_setAssociatedObject(root, &statusKey, pane, .OBJC_ASSOCIATION_RETAIN)
        return root
    }
}

private var statusKey = 0

/// The window itself, for the keys only it knows: Ctrl-Tab between tabs and Cmd-1 to
/// Cmd-4. Cmd-W is also here, and in the app menu (the kit's AppMenu).
final class DoctorPanel: NSWindow {
    weak var owner: DoctorWindow?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers ?? ""
        if flags == .command && key == "w" {
            performClose(nil)
            return true
        }
        // Ctrl-Tab arrives as a tab character (0x09) or, with Shift, as a back-tab (0x19).
        let isTab = event.keyCode == 48
        if isTab && flags.contains(.control) {
            owner?.step(flags.contains(.shift) ? -1 : 1)
            return true
        }
        if flags == .command, let n = Int(key), (1...4).contains(n) {
            owner?.select(n - 1)
            if let t = DoctorWindow.Tab(rawValue: n - 1) { owner?.started(t) }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// A document view that lays out from the top, so a short status list sits under the tabs
/// instead of at the bottom of the scroll area.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
