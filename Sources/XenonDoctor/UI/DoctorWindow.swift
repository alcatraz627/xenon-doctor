import AppKit
import ClaudeMacKit
import Combine
import SwiftUI

/// Where the window is: a tab, or a page of its Settings tab.
final class WindowPlace: ObservableObject {
    @Published var id: String
    init(_ id: String = "status") { self.id = id }
}

/// The app's one window: the banner, then its tabs. Status mirrors the menu with room for
/// the full hints and the same buttons, Tester is the live pad schematic, Controller map
/// is what each control does per game, Guide is the Stratos Xenon guide, then Settings
/// and About. The menu stays the fast path; this is where a person reads when something
/// is wrong. The first four are drawn with AppKit, the rest with SwiftUI.
final class DoctorWindow: NSObject, NSTabViewDelegate, NSWindowDelegate {
    enum Tab: Int, CaseIterable {
        case status = 0, tester = 1, map = 2, guide = 3
        var page: SettingsKit.Page {
            switch self {
            case .status: return .init("status", "Status", "checklist", .green)
            case .tester: return .init("tester", "Button tester", "gamecontroller", .blue)
            case .map: return .init("map", "Controller map", "point.topleft.down.to.point.bottomright.curvepath", .orange)
            case .guide: return .init("guide", "Controller guide", "book", .brown)
            }
        }
    }
    static let pages = Tab.allCases.map(\.page) + [.init("about", "About", "info.circle", .indigo)]
    static let settings = SettingsPage.allCases.map { SettingsKit.Page($0.rawValue, $0.title, $0.symbol, $0.tint) }
    /// What Ctrl-Tab and Cmd with a digit go through, in the order the bar shows them.
    private static var order: [String] { Tab.allCases.map(\.page.id) + ["settings", "about"] }

    /// Every way of reaching a tab lands here. The tester and the map poll only while
    /// shown, so the one that stops itself when hidden must be restarted from here.
    func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        guard let id = item?.identifier as? String, let tab = Tab.allCases.first(where: { $0.page.id == id }) else { return }
        started(tab)
    }

    private let model: XenonModel
    private let place = WindowPlace()
    private var placeWatch: AnyCancellable?
    private var window: NSWindow?
    fileprivate var tabs: NSTabView?
    /// Told when the window opens or closes, so the read timer can change pace.
    var onVisibilityChange: (() -> Void)?
    private let status = StatusPane()
    fileprivate let tester = TesterPane()
    fileprivate let map = MapPane()

    init(model: XenonModel) { self.model = model }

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

    func show(_ tab: Tab) { show(tab.page.id) }

    /// Settings is a tab of the one window, on the page that was open last.
    func showSettings() { show(SettingsKit.settingsPage(in: Self.settings)) }

    private func show(_ id: String) {
        if window == nil { build() }
        place.id = id
        GuideWindow.center(window!)
        // While the window is open the app is in the Dock and the app switchers.
        MainActor.assumeIsolated { DockPresence.windowOpened() }
        window?.makeKeyAndOrderFront(nil)
        // A tab that was already chosen is not chosen again, and its timer stopped with the window.
        if let tab = Tab.allCases.first(where: { $0.page.id == id }) { started(tab) }
        onVisibilityChange?()
        Trace.log("ordered front; visible=\(window?.isVisible ?? false) frame=\(window?.frame ?? .zero) place=\(id)")
    }

    /// Shows what `place` names. The pages that are not AppKit's share one tab.
    private func went(to id: String) {
        guard let tabs else { return }
        let own = Tab.allCases.contains { $0.page.id == id }
        if !own, let item = tabs.tabViewItems.last, item.view == nil || !(item.view is NSHostingView<WindowPage>) {
            item.view = NSHostingView(rootView: WindowPage(model: model, place: place))
        }
        tabs.selectTabViewItem(withIdentifier: own ? id : "pages")
    }

    func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated { DockPresence.windowClosed() }
        DispatchQueue.main.async { self.onVisibilityChange?() }
    }

    /// Cycles tabs from the keyboard: Ctrl-Tab forward, Ctrl-Shift-Tab back.
    func step(_ delta: Int) {
        let now = Self.settings.contains { $0.id == place.id } ? "settings" : place.id
        let n = Self.order.count, i = Self.order.firstIndex(of: now) ?? 0
        pick(((i + delta) % n + n) % n)
    }

    /// The tab at a place in the bar, for Cmd with a digit.
    fileprivate func pick(_ i: Int) {
        guard Self.order.indices.contains(i) else { return }
        place.id = Self.order[i] == "settings" ? SettingsKit.settingsPage(in: Self.settings) : Self.order[i]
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

    private static let size = NSSize(width: 720, height: 700)

    private func build() {
        let w = DoctorPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                            backing: .buffered, defer: false)
        w.owner = self
        w.delegate = self
        w.title = "Xenon Doctor"
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 620, height: 500)
        MainActor.assumeIsolated { DockPresence.decorate(w) }
        w.contentView = content()
        window = w
    }

    /// The layers: a translucent backdrop under a see-through title bar, the banner and
    /// the tabs on it, and the tab's own content (solid cards on Status) below.
    private func content() -> NSView {
        let backdrop = NSVisualEffectView(frame: NSRect(origin: .zero, size: Self.size))
        backdrop.material = .underWindowBackground
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        let bar = NSHostingView(rootView: WindowBar(model: model, place: place))
        let tv = makeTabs()
        for v in [bar, tv] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            backdrop.addSubview(v)
        }
        bar.setContentHuggingPriority(.required, for: .vertical)
        bar.setContentCompressionResistancePriority(.required, for: .vertical)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: backdrop.topAnchor),
            bar.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            tv.topAnchor.constraint(equalTo: bar.bottomAnchor),
            tv.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            tv.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            tv.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor),
        ])
        placeWatch = place.$id.sink { [weak self] id in self?.went(to: id) }
        return backdrop
    }

    private func makeTabs() -> NSTabView {
        let tv = NSTabView(frame: NSRect(origin: .zero, size: Self.size))
        tv.tabViewType = .noTabsNoBorder
        tv.drawsBackground = false
        tv.delegate = self
        let views: [Tab: NSView] = [.status: status.scrollView(), .tester: tester, .map: map, .guide: GuideWindow.scrollView()]
        for t in Tab.allCases {
            let item = NSTabViewItem(identifier: t.page.id)
            item.label = t.page.title
            item.view = views[t]
            tv.addTabViewItem(item)
        }
        tv.addTabViewItem(NSTabViewItem(identifier: "pages"))   // filled when first shown
        tabs = tv
        return tv
    }

    /// The whole window at one place, drawn from the model, for `--snapshot`.
    static func view(model: XenonModel, place id: String, size: NSSize = size) -> NSView {
        let w = DoctorWindow(model: model)
        w.place.id = id
        let root = w.content()
        root.frame = NSRect(origin: .zero, size: size)
        w.update(model.snapshot, busy: model.busy, arrived: model.arrived, checking: model.checking)
        root.layoutSubtreeIfNeeded()
        objc_setAssociatedObject(root, &ownerKey, w, .OBJC_ASSOCIATION_RETAIN)
        return root
    }
}

private var ownerKey = 0

/// The window itself, for the keys only it knows: Ctrl-Tab between tabs and Cmd-1 to
/// Cmd-6. Cmd-W is also here, and in the app menu (the kit's AppMenu).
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
        if flags == .command, let n = Int(key), (1...6).contains(n) {
            owner?.pick(n - 1)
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

    /// Draws the tab. Before the first complete read (`snap` nil) every row whose probe has
    /// answered (`arrived`) shows for real and the rest are skeletons: the icon and title
    /// are known up front, only the detail is not. No state word shows until every row is
    /// in, so a half-read chain never says "all fine". `checking` means a later read has
    /// run past half a second; the rows stay and only the footer says so.
    func update(_ snap: ChainSnapshot?, busy: RepairKind?, arrived: [Link: LinkState] = [:], checking: Bool = false) {
        Trace.log("status update: built=\(built) snap=\(snap != nil) arrived=\(arrived.count)")
        guard built else { return }
        for v in stack.arrangedSubviews { stack.removeArrangedSubview(v); v.removeFromSuperview() }
        let loading = snap == nil

        // Header: the same glyph as the menu bar, the app name, the one state word.
        let sev = snap?.severity ?? .fine
        let glyphCfg = NSImage.SymbolConfiguration(pointSize: 30, weight: .semibold).applying(.init(paletteColors: [loading ? .tertiaryLabelColor : sev.color]))
        let glyph = NSImageView(image: NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: nil)!.withSymbolConfiguration(glyphCfg)!)
        let name = label("Xenon Doctor", size: 20, weight: .bold)
        let word: NSView = loading
            ? row([StatusPane.spinner(), label("Checking", size: 14, weight: .semibold, color: .secondaryLabelColor)], spacing: 6)
            : label(sev.word, size: 14, weight: .semibold, color: sev.textColor)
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
        for link in Link.allCases {
            guard let s = loading ? arrived[link] : snap?.state(link) else {
                let sk = skeletonRow(link)
                card.addArrangedSubview(sk)
                card.setCustomSpacing(14, after: sk)
                continue
            }
            let icon = StatusPane.icon(for: s)
            let title = label(s.link.title, weight: .semibold)
            let detail = label(s.detail, color: .secondaryLabelColor)
            let head = row([icon, title, detail])
            card.addArrangedSubview(head)
            card.setCustomSpacing(4, after: head)
            if let r = s.repair {
                let working = busy == r
                let b = NSButton(title: r.title, target: self, action: #selector(tap(_:)))
                b.bezelStyle = .rounded
                b.controlSize = .regular
                b.isEnabled = busy == nil
                b.identifier = NSUserInterfaceItemIdentifier(r.rawValue)
                if let img = NSImage(systemSymbolName: r.goesThere ? "arrow.up.right.square" : "wrench.and.screwdriver.fill", accessibilityDescription: nil) {
                    b.image = img
                    b.imagePosition = .imageLeading
                }
                if !b.isEnabled { b.toolTip = working ? "Running now" : "Wait for the other fix to finish" }
                var parts: [NSView] = [b]
                if working {
                    let note = r.waitNote.map { "Working, \($0)" } ?? "Working"
                    parts += [StatusPane.spinner(), label(note, size: 12, color: .secondaryLabelColor)]
                }
                let br = row(parts, indent: 26)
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

        if snap?.playing == true {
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

        // Footer: when the rows were read, or what the read is still waiting on.
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let footer: NSStackView
        if let snap, !checking {
            let foot = label("Checked \(Ago.text(snap.takenAt))  ·  Xenon Doctor \(version)", size: 11, color: .tertiaryLabelColor)
            foot.toolTip = "Rows read \(Ago.absolute(snap.takenAt))"
            let check = NSButton(title: "Check now", target: self, action: #selector(checkNow))
            check.bezelStyle = .rounded
            check.controlSize = .small
            check.toolTip = "Read every row again"
            footer = row([foot, check], spacing: 12)
        } else {
            let waiting = Link.allCases.filter { arrived[$0] == nil }.map(\.title)
            let what = !loading || waiting.isEmpty ? "Checking" : "Waiting on " + waiting.joined(separator: ", ")
            footer = row([StatusPane.spinner(), label(what, size: 11, color: .secondaryLabelColor)], spacing: 6)
        }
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

    /// A row whose probe has not answered yet: the icon and title, which are known, and a
    /// bar where the detail will be. The bar pulses unless the Mac asks for less motion.
    private func skeletonRow(_ link: Link) -> NSView {
        let cfg = NSImage.SymbolConfiguration(pointSize: Prefs.shared.size(13), weight: .semibold)
            .applying(.init(paletteColors: [.quaternaryLabelColor]))
        let icon = NSImageView(image: NSImage(systemSymbolName: link.symbol, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) ?? NSImage())
        icon.widthAnchor.constraint(equalToConstant: 20).isActive = true
        let title = label(link.title, weight: .semibold, color: .secondaryLabelColor)
        let bar = NSView()
        bar.wantsLayer = true
        bar.layer?.cornerRadius = 4
        bar.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        bar.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            bar.widthAnchor.constraint(equalToConstant: link == .pad ? 210 : 150),
            bar.heightAnchor.constraint(equalToConstant: Prefs.shared.size(10)),
        ])
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1.0
            pulse.toValue = 0.4
            pulse.duration = 0.8
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            bar.layer?.add(pulse, forKey: "pulse")
        }
        let h = row([icon, title, bar])
        h.alignment = .centerY
        h.setAccessibilityElement(true)
        h.setAccessibilityLabel("\(link.title), checking")
        return h
    }

    /// The small system spinner, already turning.
    static func spinner() -> NSProgressIndicator {
        let p = NSProgressIndicator()
        p.style = .spinning
        p.controlSize = .small
        p.isIndeterminate = true
        p.startAnimation(nil)
        p.setAccessibilityLabel("Checking")
        return p
    }

    /// The row's symbol, tinted by its state, with the state as its spoken name.
    static func icon(for s: LinkState) -> NSImageView {
        let cfg = NSImage.SymbolConfiguration(pointSize: Prefs.shared.size(13), weight: .semibold)
            .applying(.init(paletteColors: [s.dotColor]))
        let img = NSImage(systemSymbolName: s.link.symbol, accessibilityDescription: "\(s.link.title), \(s.ok ? "fine" : s.severity.word)")?
            .withSymbolConfiguration(cfg) ?? NSImage()
        let v = NSImageView(image: img)
        v.widthAnchor.constraint(equalToConstant: 20).isActive = true
        // The colour is the state; the tooltip says it in words.
        v.toolTip = s.ok ? (s.idle ? "Fine, nothing running" : "Fine") : (s.severity == .fixable ? "One click fixes this" : "Needs you")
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
