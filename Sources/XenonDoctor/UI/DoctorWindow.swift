import AppKit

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

    func update(_ snap: ChainSnapshot?, busy: RepairKind?) {
        status.update(snap, busy: busy)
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
    static func statusView(_ snap: ChainSnapshot?, size: NSSize) -> NSView {
        let pane = StatusPane()
        let tv = NSTabView(frame: NSRect(origin: .zero, size: size))
        tv.tabViewType = .noTabsNoBorder
        tv.drawsBackground = false
        let item = NSTabViewItem(identifier: "status")
        item.view = pane.scrollView()
        tv.addTabViewItem(item)
        let root = content(tabs: tv, owner: nil)
        root.frame = NSRect(origin: .zero, size: size)
        pane.update(snap, busy: nil)
        root.layoutSubtreeIfNeeded()
        objc_setAssociatedObject(root, &statusKey, pane, .OBJC_ASSOCIATION_RETAIN)
        return root
    }
}

private var statusKey = 0

/// The window itself, for the keys only it knows: Ctrl-Tab between tabs and Cmd-1 to
/// Cmd-4. Cmd-W is also here, and in the app menu (AppMenu.swift).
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

/// The Status tab: the four links laid out with their full text, each broken one with its
/// button under it, so nothing is abbreviated the way the menu has to abbreviate.
final class StatusPane {
    var onRepair: ((RepairKind) -> Void)?
    var onCheckNow: (() -> Void)?

    private let stack = NSStackView()
    private let scroll = NSScrollView()
    private var built = false

    func scrollView() -> NSScrollView {
        if !built {
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 10
            stack.edgeInsets = NSEdgeInsets(top: 22, left: 26, bottom: 22, right: 26)
            stack.translatesAutoresizingMaskIntoConstraints = false
            let doc = FlippedView()
            doc.addSubview(stack)
            doc.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: doc.topAnchor),
                stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
                stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
            ])
            scroll.documentView = doc
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true  // the rows fit; the bar only appears if they ever do not
            scroll.drawsBackground = false
            NSLayoutConstraint.activate([
                doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            ])
            built = true
        }
        return scroll
    }

    private func label(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: text)
        l.font = NSFont.systemFont(ofSize: Prefs.shared.size(size), weight: weight)
        l.textColor = color
        l.isSelectable = false
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return l
    }

    private func row(_ views: [NSView], spacing: CGFloat = 8, indent: CGFloat = 0) -> NSStackView {
        let h = NSStackView(views: views)
        h.orientation = .horizontal
        h.alignment = .firstBaseline
        h.spacing = spacing
        h.edgeInsets = NSEdgeInsets(top: 0, left: indent, bottom: 0, right: 0)
        return h
    }

    func update(_ snap: ChainSnapshot?, busy: RepairKind?) {
        Trace.log("status update: built=\(built) snap=\(snap != nil)")
        guard built else { return }
        for v in stack.arrangedSubviews { stack.removeArrangedSubview(v); v.removeFromSuperview() }
        Trace.log("status update: cleared")

        // Header: the same glyph as the menu bar, the app name, the one state word.
        let sev = snap?.severity ?? .fine
        let glyphCfg = NSImage.SymbolConfiguration(pointSize: 30, weight: .semibold).applying(.init(paletteColors: [snap == nil ? .secondaryLabelColor : sev.color]))
        let glyph = NSImageView(image: NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: nil)!.withSymbolConfiguration(glyphCfg)!)
        let name = label("Xenon Doctor", size: 20, weight: .bold)
        let word = label(snap == nil ? "checking" : sev.word, size: 14, weight: .semibold, color: snap == nil ? .secondaryLabelColor : sev.textColor)
        let titles = NSStackView(views: [name, word])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 1
        let header = NSStackView(views: [glyph, titles])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 12
        stack.addArrangedSubview(header)
        stack.setCustomSpacing(18, after: header)
        Trace.log("status update: header added")

        guard let snap = snap else { return }
        // The rows sit on one solid card over the translucent backdrop (layered, not blanket).
        let card = NSStackView()
        card.orientation = .vertical
        card.alignment = .leading
        card.spacing = 10
        card.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        let box = NSBox()
        box.boxType = .custom
        box.fillColor = .controlBackgroundColor
        box.borderColor = .separatorColor
        box.borderWidth = 1
        box.cornerRadius = 10
        box.contentViewMargins = .zero
        box.contentView = card
        stack.addArrangedSubview(box)
        box.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -52).isActive = true
        for s in snap.links {
            Trace.log("status update: row \(s.link)")
            let icon = StatusPane.icon(for: s)
            let title = label(s.link.title, weight: .semibold)
            let detail = label(s.detail, color: .secondaryLabelColor)
            let head = row([icon, title, detail])
            card.addArrangedSubview(head)
            card.setCustomSpacing(4, after: head)
            if let r = s.repair {
                let working = busy == r
                let b = NSButton(title: working ? "\(r.title), working…" : r.title, target: self, action: #selector(tap(_:)))
                b.bezelStyle = .rounded
                b.controlSize = .regular
                b.isEnabled = !working && busy == nil
                b.identifier = NSUserInterfaceItemIdentifier(r.rawValue)
                if let img = NSImage(systemSymbolName: r.goesThere ? "arrow.up.right.square" : "wrench.and.screwdriver.fill", accessibilityDescription: nil) {
                    b.image = img
                    b.imagePosition = .imageLeading
                }
                let br = row([b], indent: 26)
                card.addArrangedSubview(br)
                card.setCustomSpacing(4, after: br)
            }
            if let h = s.hint {
                let hint = label(h, size: 12, color: .secondaryLabelColor)
                let hr = row([hint], indent: 26)
                card.addArrangedSubview(hr)
                hint.widthAnchor.constraint(lessThanOrEqualToConstant: 500).isActive = true
            }
            card.setCustomSpacing(14, after: card.arrangedSubviews.last!)
        }
        stack.setCustomSpacing(14, after: box)

        if snap.playing {
            // The fifth row, only while the game is up: a breathing green dot and the line.
            let dot = NSImageView(image: StatusPane.dot(.systemGreen, size: 14))
            dot.wantsLayer = true
            let breathe = CABasicAnimation(keyPath: "opacity")
            breathe.fromValue = 1.0
            breathe.toValue = 0.3
            breathe.duration = 0.9
            breathe.autoreverses = true
            breathe.repeatCount = .infinity
            breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            dot.layer?.add(breathe, forKey: "breathe")
            let egg = row([dot, label(ChainSnapshot.playingLine, weight: .semibold)])
            stack.addArrangedSubview(egg)
            stack.setCustomSpacing(14, after: egg)
        }

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let foot = label("Checked \(Ago.text(snap.takenAt))  ·  Xenon Doctor \(version)", size: 11, color: .tertiaryLabelColor)
        foot.toolTip = "Rows read \(Ago.absolute(snap.takenAt))"
        let check = NSButton(title: "Check now", target: self, action: #selector(checkNow))
        check.bezelStyle = .rounded
        check.controlSize = .small
        let footer = row([foot, check], spacing: 12)
        stack.setCustomSpacing(10, after: stack.arrangedSubviews.last!)
        stack.addArrangedSubview(footer)
        DispatchQueue.main.async { [self] in
            Trace.log("status pane: rows=\(stack.arrangedSubviews.count) scroll=\(scroll.frame) doc=\(scroll.documentView?.frame ?? .zero) stack=\(stack.frame) inWindow=\(scroll.window != nil) hidden=\(scroll.isHiddenOrHasHiddenAncestor)")
        }
    }

    @objc private func tap(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let kind = RepairKind(rawValue: raw) else { return }
        onRepair?(kind)
    }

    @objc private func checkNow() { onCheckNow?() }

    /// The row's symbol, tinted by its state, with the state as its spoken name.
    static func icon(for s: LinkState) -> NSImageView {
        let cfg = NSImage.SymbolConfiguration(pointSize: Prefs.shared.size(13), weight: .semibold)
            .applying(.init(paletteColors: [s.dotColor]))
        let img = NSImage(systemSymbolName: s.link.symbol, accessibilityDescription: "\(s.link.title), \(s.ok ? "fine" : s.severity.word)")?
            .withSymbolConfiguration(cfg) ?? NSImage()
        let v = NSImageView(image: img)
        v.widthAnchor.constraint(equalToConstant: 20).isActive = true
        return v
    }

    static func dot(_ color: NSColor, size: CGFloat = 12) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: size / 6, dy: size / 6)).fill()
            return true
        }
        img.isTemplate = false
        return img
    }
}

/// A document view that lays out from the top, so a short status list sits under the tabs
/// instead of at the bottom of the scroll area.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
