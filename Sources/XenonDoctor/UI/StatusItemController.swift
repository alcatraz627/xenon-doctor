import AppKit
import ClaudeMacKit
import Combine
import GameController
import SwiftUI

/// The menu bar item and what hangs from it. The glyph is a game controller tinted by the
/// worst link: green all fine, grey not known, yellow a button fixes it, red needs a person. When
/// something is wrong a two-word hint sits next to it. Hovering shows a small card with
/// the one thing wrong; clicking opens the panel with every row, its fix button, and the
/// ways into the window and Settings.
final class StatusItemController: NSObject {
    private let item: NSStatusItem
    let model = XenonModel()
    private lazy var doctor = DoctorWindow(model: model)
    let updater = Updater()

    private let panel = HangingPanel(interactive: true)
    private let hover = HangingPanel(interactive: false)
    private lazy var outside = OutsideClick(icon: item) { [weak self] in
        self?.closePanel()
    }
    private var hoverWork: DispatchWorkItem?
    private var widget: DesktopWidget?
    private var channelWatch: AnyCancellable?

    private var timer: Timer?
    private var busy = false
    /// How often the chain is read. Often while someone is looking, rarely otherwise:
    /// the glyph still follows a pad arriving or leaving at once, through notifications.
    static let lookingInterval: TimeInterval = 5
    static let idleInterval: TimeInterval = 60

    override init() {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        if let button = item.button {
            button.target = self
            button.action = #selector(clicked)
            button.setAccessibilityLabel("Xenon Doctor")
            button.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                                  owner: self, userInfo: nil))
        }
        panel.onCancel = { [weak self] in self?.closePanel() }
        panel.onCommandKey = { [weak self] k in self?.commandKey(k) ?? false }

        model.onRepair = { [weak self] kind in self?.run(kind) }
        model.onAction = { [weak self] a in self?.perform(a) }
        model.onSettings = { [weak self] in self?.openSettings() }
        model.onCheckNow = { [weak self] in self?.refresh() }
        PadList.shared.onChange = { [weak self] in self?.refresh() }
        model.onCheckUpdates = { [weak self] in self?.updater.check(force: true) }
        model.onInstallUpdate = { [weak self] in self?.updater.installAvailable() }
        doctor.onRepair = { [weak self] kind in self?.run(kind) }
        doctor.onCheckNow = { [weak self] in self?.refresh() }
        updater.onChange = { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.model.update = self.updater.state
                self.model.lastUpdateCheck = self.updater.lastCheck
            }
        }
        // A display change can strand an open panel on the wrong screen.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.closePanel()
            self?.hideHover()
        }
        // Text size changes redraw the Status tab, which is AppKit and does not watch Prefs.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.redrawWindow()
        }

        paintGlyph(nil)
        MainActor.assumeIsolated { widget = DesktopWidget(model: model) }
        refresh()
        schedule()
        // A pad arriving or leaving re-reads the rows at once, so the glyph never trails it.
        for name in [PadBattery.padsChanged, .GCControllerDidConnect, .GCControllerDidDisconnect] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        }
        doctor.onVisibilityChange = { [weak self] in self?.schedule() }
        updater.startPolling()
        channelWatch = Prefs.shared.$channel.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updater.channelChanged() }
        model.lastUpdateCheck = updater.lastCheck
    }

    /// Someone is looking when the panel or the window is up.
    private var looking: Bool { panel.isVisible || doctor.isVisible }

    /// Restarts the read timer at the pace that fits: every 5 s while looking, every
    /// minute otherwise, with a tolerance so macOS can batch the wake-ups.
    func schedule() {
        let interval = looking ? Self.lookingInterval : Self.idleInterval
        if let t = timer, t.isValid, t.timeInterval == interval { return }
        timer?.invalidate()
        timer = Self.readTimer(looking: looking) { [weak self] in self?.refresh() }
    }

    /// The timer behind every read, for the app and for `--measure`.
    static func readTimer(looking: Bool, _ read: @escaping () -> Void) -> Timer {
        let t = Timer(timeInterval: looking ? lookingInterval : idleInterval, repeats: true) { _ in read() }
        t.tolerance = t.timeInterval * 0.2
        RunLoop.main.add(t, forMode: .common)
        return t
    }

    private var reading = false
    /// Asked for while a read was running, which may have started from what has since changed.
    private var readAgain = false

    /// Reads the chain once. The first read streams each row in as its probe answers;
    /// later reads keep the rows on screen and only show "Checking" if they run past
    /// half a second, because a quicker wait needs no sign at all.
    func refresh() {
        guard !busy else { return }
        guard !reading else { readAgain = true; return }
        (reading, readAgain) = (true, false)
        let firstLoad = model.snapshot == nil
        let slow = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.model.checking = true
            self.redrawWindow()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: slow)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let snap = Chain.standard().snapshot(onRow: firstLoad ? { s in
                DispatchQueue.main.async {
                    guard let self, self.model.snapshot == nil else { return }
                    self.model.arrived[s.link] = s
                    self.redrawWindow()
                }
            } : nil)
            DispatchQueue.main.async {
                guard let self else { return }
                slow.cancel()
                self.reading = false
                self.model.checking = false
                self.apply(snap)
                if self.readAgain { self.refresh() }
            }
        }
    }

    private func apply(_ snap: ChainSnapshot) {
        model.snapshot = snap
        model.arrived = [:]
        paintGlyph(snap)
        redrawWindow()
    }

    private func redrawWindow() {
        doctor.update(model.snapshot, busy: model.busy, arrived: model.arrived, checking: model.checking)
    }

    // MARK: glyph

    private func paintGlyph(_ full: ChainSnapshot?) {
        guard let button = item.button else { return }
        let snap = full?.menuBar
        let sev = snap?.severity ?? .fine
        let color: NSColor = snap == nil ? .secondaryLabelColor : sev.color
        let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
            .applying(.init(paletteColors: [color]))
        let image = NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: "Xenon Doctor")?
            .withSymbolConfiguration(cfg)
        image?.isTemplate = false
        button.image = image
        if let worst = snap?.worst, worst.severity > .unknown {
            button.title = " " + worst.shortHint
            button.imagePosition = .imageLeading
            button.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        } else {
            button.title = ""
            button.imagePosition = .imageOnly
        }
        // The hover card replaces the tooltip; the spoken name carries the state.
        button.toolTip = nil
        button.setAccessibilityValue(snap.map { $0.headline } ?? "checking")
    }

    // MARK: hover card

    // The names are spelled out because macOS calls these two and Swift would export others.
    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) {
        guard !panel.isVisible else { return }
        hoverWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.showHover() }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    @objc(mouseExited:) func mouseExited(with event: NSEvent) {
        hoverWork?.cancel()
        hideHover()
    }

    private func showHover() {
        guard !panel.isVisible, let button = item.button else { return }
        // A fresh host each time, so nothing in the card runs while it is hidden.
        let host = NSHostingView(rootView: HoverCard(model: model))
        host.frame.size = host.fittingSize
        hover.contentView = host
        hover.hang(below: button)
        hover.alphaValue = 0
        hover.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; hover.animator().alphaValue = 1 }
    }

    private func hideHover() {
        guard hover.isVisible else { return }
        hover.orderOut(nil)
        hover.contentView = nil
    }

    // MARK: panel

    @objc private func clicked() {
        hoverWork?.cancel()
        hideHover()
        if panel.isVisible { closePanel() } else if !outside.justClosed { openPanel() }
    }

    private func openPanel() {
        guard let button = item.button else { return }
        refresh()
        let host = NSHostingController(rootView: PanelView(model: model)
            .background(SettingsKit.FirstFocus().frame(width: 0, height: 0).accessibilityHidden(true)))
        host.sizingOptions = [.preferredContentSize]
        panel.contentViewController = host
        panel.hang(below: button)
        panel.makeKeyAndOrderFront(nil)
        button.highlight(true)
        outside.start()
        schedule()
    }

    func closePanel() {
        outside.stop()
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        panel.contentViewController = nil
        item.button?.highlight(false)
        schedule()
    }

    private func commandKey(_ k: String) -> Bool {
        if k == "q" { NSApp.terminate(nil); return true }
        if k == "," { openSettings(); return true }
        guard let a = Prefs.shared.action(forKey: k) else { return false }
        perform(a)
        return true
    }

    // MARK: actions

    private func run(_ kind: RepairKind) {
        guard !busy else { return }
        if kind == .addPad { closePanel(); doctor.show(SettingsPage.general); schedule(); return }
        busy = true
        model.busy = kind
        redrawWindow()
        // The chain is read again after the repair and shown as is; a repair never paints
        // its own row green.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let (_, chain) = Repairs.runAndReread(kind)
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                self.model.busy = nil
                self.apply(chain)
            }
        }
    }

    private func perform(_ a: Prefs.Action) {
        closePanel()
        switch a {
        case .open: doctor.show(.status)
        case .tester: doctor.show(.tester)
        case .map:
            // The game that is up is the one whose buttons are being looked for.
            if let game = model.snapshot?.menuBar.links.first(where: { $0.link.isGame }).flatMap({ Game.forLink($0.link) }) { doctor.showMap(for: game) } else { doctor.show(.map) }
        case .guide: doctor.show(.guide)
        }
        schedule()
    }

    @objc func openSettings() {
        closePanel()
        doctor.showSettings()
        schedule()
    }

    func resizeWindow(to size: NSSize) { doctor.resize(to: size) }

    func open(_ which: String) {
        switch which {
        case "guide": doctor.show(.guide)
        case "tester": doctor.show(.tester)
        case "map": doctor.show(.map)
        case "map-factorio": doctor.showMap(for: .factorio)
        case "map-undertale": doctor.showMap(for: .undertale)
        case "settings": doctor.showSettings()
        case "menu", "panel":
            // Opens the panel once the first snapshot is in, so it can be screenshotted.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in self?.openPanel() }
        default: doctor.show(.status)
        }
        schedule()
    }
}
