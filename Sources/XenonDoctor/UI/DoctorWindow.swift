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
    /// Every setting by name. The row with the same id is lit when the search is on it.
    @MainActor static let search = SettingsKit.Search([
        .init("dock", "Show in Dock and app switcher", page: "general", words: "cmd tab icon window"),
        .init("pads", "Controllers", page: "general", words: "pads add remove bluetooth address"),
        .init("theme", "Theme", page: "appearance", words: "dark light"),
        .init("size", "Text size", page: "appearance", words: "larger smaller zoom scale"),
        .init("channel", "Channel", page: "updates", words: "beta stable pre-release"),
        .init("check", "Check now", page: "updates", words: "update version new download"),
    ] + Prefs.Action.allCases.map { .init("key-\($0.rawValue)", $0.title, page: "keyboard", words: "shortcut key panel") }
      + [.init("keys", "Standard shortcuts", page: "keyboard", words: "keys cmd quit close esc")],
        pages: settings, kept: "settings.search")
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
        set { status.onRepair = newValue; tester.details.onRepair = newValue ?? { _ in } }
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
        tester.update(snap, busy: busy)
    }

    func show(_ tab: Tab) { show(tab.page.id) }
    func show(_ page: SettingsPage) { show(page.rawValue) }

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
            // It is made while the place is still changing, too late to be told of that change.
            DispatchQueue.main.async { [place] in place.objectWillChange.send() }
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
        bar.safeAreaRegions = []   // the bar leaves room for the title bar itself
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

/// A document view that lays out from the top, so a short status list sits under the tabs
/// instead of at the bottom of the scroll area.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
