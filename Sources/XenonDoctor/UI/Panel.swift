import AppKit
import ClaudeMacKit
import SwiftUI

/// What the panel, the hover card and Settings show, in one place SwiftUI can watch.
/// The status item controller writes it after each read of the chain.
final class XenonModel: ObservableObject {
    /// The last complete reading. Nil until the first read has every row.
    @Published var snapshot: ChainSnapshot?
    /// During the first read only: the rows that have answered so far.
    @Published var arrived: [Link: LinkState] = [:]
    /// True when a read has run longer than half a second; a quicker one shows nothing.
    @Published var checking = false
    @Published var busy: RepairKind?
    @Published var update: Updater.State = .idle
    @Published var lastUpdateCheck: Date?

    var onRepair: (RepairKind) -> Void = { _ in }
    var onAction: (Prefs.Action) -> Void = { _ in }
    var onSettings: () -> Void = {}
    var onCheckNow: () -> Void = {}
    var onCheckUpdates: () -> Void = {}
    var onInstallUpdate: () -> Void = {}
}

/// A borderless panel that hangs from the menu bar, the way audio-doctor and NTFSUtil
/// do it, instead of a menu or a popover with an arrow.
///
/// It can take key, so its buttons and shortcuts work, without activating the app. Its
/// top edge stays put once placed, so a growing or shrinking panel extends downward.
final class AnchoredPanel: NSPanel {
    var onCancel: (() -> Void)?
    /// A Cmd-key press while the panel is key. Returns true when it was handled.
    var onCommandKey: ((String) -> Bool)?
    var keepsTopEdge = false
    private let interactive: Bool

    init(interactive: Bool) {
        self.interactive = interactive
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        ignoresMouseEvents = !interactive
    }

    override var canBecomeKey: Bool { interactive }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel?() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, let k = event.charactersIgnoringModifiers?.lowercased(), onCommandKey?(k) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        var r = frameRect
        if keepsTopEdge, frame.height > 0, r.height != frame.height { r.origin.y = frame.maxY - r.height }
        super.setFrame(r, display: flag)
    }

    /// Place the panel just below `button`, centred on it but kept on screen.
    func anchor(below button: NSStatusBarButton) {
        guard let bw = button.window, let screen = bw.screen ?? NSScreen.main else { return }
        let b = bw.convertToScreen(button.convert(button.bounds, to: nil))
        let size = contentView?.fittingSize ?? frame.size
        let vis = screen.visibleFrame
        let x = min(max(b.midX - size.width / 2, vis.minX + 6), vis.maxX - size.width - 6)
        keepsTopEdge = false
        setFrame(NSRect(x: x, y: b.minY - size.height - 5, width: size.width, height: size.height), display: true)
        keepsTopEdge = true
    }
}

extension Severity {
    var swiftColor: Color { Color(nsColor: textColor) }
}

extension LinkState {
    var iconColor: Color { Color(nsColor: dotColor) }
}

/// A row's icon: the link's symbol tinted by its state, with the state as its spoken name.
struct LinkIcon: View {
    let state: LinkState
    var size: CGFloat = 13

    var body: some View {
        Image(systemName: state.link.symbol)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(state.iconColor)
            .frame(width: size + 7)
            .accessibilityLabel("\(state.link.title), \(state.ok ? "fine" : state.severity.word)")
    }
}

/// The panel that hangs from the menu bar icon: the state, one row per link with the
/// button that fixes it, and the ways into the window.
struct PanelView: View {
    @ObservedObject var model: XenonModel
    @ObservedObject var prefs = Prefs.shared
    /// What the pointer is over, said in the footer line. macOS shows no tooltips in a
    /// non-activating panel, so this line is the panel's tooltip.
    @State private var hint = ""
    /// The row under the pointer.
    @State private var over: Link?

    init(model: XenonModel, over: Link? = nil) {
        self.model = model
        _over = State(initialValue: over)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().padding(.horizontal, 12)
            rows.padding(.vertical, 8)
            if let u = updateRow { Divider().padding(.horizontal, 12); u }
            Divider().padding(.horizontal, 12)
            footer
            hintLine
        }
        .frame(width: 340)
        .background(VisualEffect(material: .popover, cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
    }

    private var snap: ChainSnapshot? { model.snapshot?.menuBar }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: prefs.size(20), weight: .semibold))
                .foregroundStyle(snap.map { Color(nsColor: $0.severity.color) } ?? .secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Xenon Doctor").font(.system(size: prefs.size(14), weight: .bold))
                if let snap {
                    Text(snap.severity.word)
                        .font(.system(size: prefs.size(12), weight: .semibold))
                        .foregroundStyle(snap.severity.swiftColor)
                } else {
                    // No state word until every row has answered: a half-read chain is not "all fine".
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.mini)
                        Text("Checking").font(.system(size: prefs.size(12), weight: .semibold)).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            Button(action: model.onSettings) {
                Image(systemName: "gearshape").font(.system(size: 13)).frame(width: 28, height: 24)
            }
            .buttonStyle(SoftButton())
            // The panel opens with no control picked; a ring on the gear reads as a selection.
            .focusable(false)
            .hoverHint("Settings (Cmd-,)", $hint)
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    /// The rows the panel shows: every non-game link, plus a game while it is in play.
    /// Before the first complete read, the rows that have answered and a skeleton for each
    /// shared link still out (a game only appears once its probe says it is in play).
    @ViewBuilder private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let snap {
                ForEach(Array(snap.links.enumerated()), id: \.element.link) { i, s in row(s.link, i, snap.links) }
                if snap.playing {
                    HStack(spacing: 9) {
                        BreathingDot().frame(width: 16, height: 16).frame(width: disc)
                        Text(ChainSnapshot.playingLine).font(.system(size: prefs.size(13), weight: .semibold))
                    }
                    .padding(.top, 2).padding(.bottom, 3)
                }
            } else {
                let links = Link.allCases.filter { !$0.isGame || model.arrived[$0]?.inPlay == true }
                ForEach(Array(links.enumerated()), id: \.element) { i, link in row(link, i, links.map { model.arrived[$0] }) }
            }
        }
        .padding(.horizontal, 14)
    }

    private var disc: CGFloat { prefs.size(25) }

    /// A link on its cable. `chain` is the rows shown, and this one is at `i`; one that has
    /// not answered yet keeps its place with a grey bar.
    private func row(_ link: Link, _ i: Int, _ chain: [LinkState?]) -> some View {
        let lit = over == link, s = chain[i]
        return HStack(alignment: .top, spacing: 9) {
            VStack(spacing: 0) {
                Disc(state: s, link: link, size: disc, lit: lit)
                if i + 1 < chain.count {
                    Cable(flow: .below(i, chain), lit: over.flatMap { o in chain.firstIndex { $0?.link == o } }.map { $0 > i } ?? false,
                          runs: snap?.playing == true ? Double(i) * Runner.pass : nil)
                        .frame(minHeight: 9, maxHeight: .infinity)
                }
            }
            Group { if let s { words(s) } else { waiting(link) } }
                .padding(.vertical, 3).padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: disc, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(lit ? 0.08 : 0)))
                .padding(.horizontal, -6).padding(.bottom, i + 1 < chain.count ? 8 : 4)
                .animation(Motion.fast, value: lit)
        }
        .fixedSize(horizontal: false, vertical: true)
        .onHover { over = $0 ? link : over == link ? nil : over }
    }

    private func waiting(_ link: Link) -> some View {
        HStack(spacing: 7) {
            Text(link.title).font(.system(size: prefs.size(13), weight: .semibold)).foregroundStyle(.secondary)
            SkeletonBar(width: link == .pad ? 150 : 110, height: prefs.size(10))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(link.title), checking")
    }

    private func words(_ s: LinkState) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Text(s.link.title).font(.system(size: prefs.size(13), weight: .semibold))
                Text(Charge.without(s.detail)).font(.system(size: prefs.size(12))).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                if let c = Charge(detail: s.detail) { BatteryView(charge: c, height: prefs.size(13)) }
            }
            .hoverHint(s.detail, $hint)
            .accessibilityElement(children: .combine)
            .accessibilityValue(s.ok ? "fine" : s.severity.word)
            if let r = s.repair {
                let working = model.busy == r
                HStack(spacing: 6) {
                    Button {
                        model.onRepair(r)
                    } label: {
                        Label(r.title, systemImage: r.goesThere ? "arrow.up.right.square" : "wrench.and.screwdriver.fill")
                            .font(.system(size: prefs.size(12), weight: .semibold))
                    }
                    .buttonStyle(FixButton(tint: Color(nsColor: s.severity.color), lit: over == s.link))
                    .disabled(model.busy != nil)
                    .hoverHint(r.goesThere ? "Opens where you finish this yourself" : "Fixes this row, then reads every row again", $hint)
                    if working {
                        ProgressView().controlSize(.mini)
                        Text(r.waitNote.map { "Working, \($0)" } ?? "Working")
                            .font(.system(size: prefs.size(11))).foregroundStyle(.secondary)
                    }
                }
            }
            if let h = s.menuHint {
                Text(h).font(.system(size: prefs.size(11))).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var updateRow: AnyView? {
        switch model.update {
        case .available(let r):
            return AnyView(Button(action: model.onInstallUpdate) {
                Label("Update to \(r.tag) and relaunch", systemImage: "arrow.down.circle.fill")
            }
            .buttonStyle(.borderless).padding(.horizontal, 14).padding(.vertical, 8))
        case .downloading:
            return AnyView(Label("Updating, the app will relaunch", systemImage: "hourglass")
                .foregroundStyle(.secondary).padding(.horizontal, 14).padding(.vertical, 8))
        case .failed(let why):
            return AnyView(Text("Update failed: \(why)").font(.system(size: prefs.size(11)))
                .foregroundStyle(.secondary).padding(.horizontal, 14).padding(.vertical, 8))
        default:
            return nil
        }
    }

    private var footer: some View {
        HStack(spacing: 4) {
            ForEach(Prefs.Action.allCases) { a in
                Button { model.onAction(a) } label: {
                    Image(systemName: a.symbol).font(.system(size: 13)).frame(width: 30, height: 24)
                }
                .buttonStyle(SoftButton())
                .hoverHint("\(a.title) (Cmd-\(prefs.key(a).uppercased()))", $hint)
                .accessibilityLabel(a.title)
            }
            Spacer()
            Button { NSApp.terminate(nil) } label: {
                Image(systemName: "power").font(.system(size: 13)).frame(width: 30, height: 24)
            }
            .buttonStyle(SoftButton())
            .hoverHint("Quit Xenon Doctor (Cmd-Q)", $hint)
            .accessibilityLabel("Quit Xenon Doctor")
        }
        .padding(.horizontal, 8).padding(.top, 6)
    }

    /// The panel's tooltip line. With nothing under the pointer it says when the rows were
    /// read, so the line is never empty and never stale.
    private var hintLine: some View {
        Text(hint.isEmpty ? restingHint : hint)
            .font(.system(size: prefs.size(11)))
            .foregroundStyle(hint.isEmpty ? .tertiary : .secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.bottom, 8).padding(.top, 2)
            .animation(Motion.fast, value: hint)
    }

    private var restingHint: String {
        if model.snapshot == nil {
            let waiting = Link.allCases.filter { !$0.isGame && model.arrived[$0] == nil }.map(\.title)
            return waiting.isEmpty ? "Checking" : "Waiting on " + waiting.joined(separator: ", ")
        }
        if model.checking { return "Checking" }
        return model.snapshot.map { "Checked \(Ago.text($0.takenAt))" } ?? ""
    }
}

extension View {
    /// Says `text` in a panel's hint line while the pointer is over this view, and clears
    /// it on leaving. The panel form of a tooltip.
    func hoverHint(_ text: String, _ hint: Binding<String>) -> some View {
        onHover { inside in
            if inside { hint.wrappedValue = text } else if hint.wrappedValue == text { hint.wrappedValue = "" }
        }
    }
}

/// The glance on hover: the state in a word, the one thing wrong and what clears it.
struct HoverCard: View {
    @ObservedObject var model: XenonModel
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        let snap = model.snapshot?.menuBar
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "gamecontroller.fill")
                    .foregroundStyle(snap.map { Color(nsColor: $0.severity.color) } ?? .secondary)
                Text("Xenon Doctor").font(.system(size: prefs.size(12), weight: .bold))
                if let snap {
                    Text(snap.severity.word)
                        .font(.system(size: prefs.size(12), weight: .semibold))
                        .foregroundStyle(snap.severity.swiftColor)
                } else {
                    ProgressView().controlSize(.mini)
                    Text("Checking").font(.system(size: prefs.size(12), weight: .semibold)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let c = snap?.state(.pad).flatMap({ Charge(detail: $0.detail) }) { BatteryView(charge: c, height: prefs.size(12)) }
            }
            if let w = snap?.worst {
                HStack(spacing: 6) {
                    LinkIcon(state: w, size: prefs.size(11))
                    Text("\(w.link.title): \(w.detail)").font(.system(size: prefs.size(12)))
                }
                if let h = w.menuHint {
                    Text(h).font(.system(size: prefs.size(11))).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if snap?.playing == true {
                Text(ChainSnapshot.playingLine).font(.system(size: prefs.size(12)))
            } else if snap != nil {
                Text("Bluetooth, the pad and Steam are ready.").font(.system(size: prefs.size(12)))
            }
        }
        .padding(12)
        .frame(width: 280, alignment: .leading)
        .background(VisualEffect(material: .popover, cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
    }
}
