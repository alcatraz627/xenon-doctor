import AppKit
import SwiftUI

/// What the panel, the hover card and Settings show, in one place SwiftUI can watch.
/// The status item controller writes it after each read of the chain.
final class XenonModel: ObservableObject {
    @Published var snapshot: ChainSnapshot?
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

/// The system's translucent backdrop: what is behind the window shows through, blurred.
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var cornerRadius: CGFloat = 0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        // Active even though the app is rarely frontmost; inactive turns it flat grey.
        v.state = .active
        v.wantsLayer = true
        v.layer?.cornerRadius = cornerRadius
        v.layer?.cornerCurve = .continuous
        v.layer?.masksToBounds = cornerRadius > 0
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
        v.layer?.cornerRadius = cornerRadius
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().padding(.horizontal, 12)
            rows.padding(.vertical, 8)
            if let u = updateRow { Divider().padding(.horizontal, 12); u }
            Divider().padding(.horizontal, 12)
            footer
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
                Text(snap?.severity.word ?? "checking")
                    .font(.system(size: prefs.size(12), weight: .semibold))
                    .foregroundStyle(snap.map { $0.severity.swiftColor } ?? .secondary)
            }
            Spacer()
            Button(action: model.onSettings) {
                Image(systemName: "gearshape").font(.system(size: 13))
            }
            .buttonStyle(.borderless)
            // The panel opens with no control picked; a ring on the gear reads as a selection.
            .focusable(false)
            .help("Settings (Cmd-,)")
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    @ViewBuilder private var rows: some View {
        if let snap {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(snap.links, id: \.link) { s in row(s) }
                if snap.playing {
                    HStack(spacing: 8) {
                        Circle().fill(Color.green).frame(width: 9, height: 9).modifier(Breathing())
                        Text(ChainSnapshot.playingLine).font(.system(size: prefs.size(13), weight: .semibold))
                    }
                }
            }
            .padding(.horizontal, 14)
        } else {
            Text("Reading Bluetooth, the pad, Steam and the games…")
                .font(.system(size: prefs.size(12))).foregroundStyle(.secondary)
                .padding(.horizontal, 14)
        }
    }

    private func row(_ s: LinkState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                LinkIcon(state: s, size: prefs.size(12))
                Text(s.link.title).font(.system(size: prefs.size(13), weight: .semibold))
                Text(s.detail).font(.system(size: prefs.size(12))).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .help(s.hint ?? "")
            if let r = s.repair {
                let working = model.busy == r
                Button {
                    model.onRepair(r)
                } label: {
                    Label(working ? "\(r.title), working…" : r.title,
                          systemImage: working ? "hourglass" : (r.goesThere ? "arrow.up.right.square" : "wrench.and.screwdriver.fill"))
                        .font(.system(size: prefs.size(12), weight: .medium))
                }
                .controlSize(.small)
                .disabled(model.busy != nil)
                .padding(.leading, 27)
            }
            if let h = s.menuHint {
                Text(h).font(.system(size: prefs.size(11))).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 27)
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
                .buttonStyle(.borderless)
                .help("\(a.title) (Cmd-\(prefs.key(a).uppercased()))")
                .accessibilityLabel(a.title)
            }
            Spacer()
            Button { NSApp.terminate(nil) } label: {
                Image(systemName: "power").font(.system(size: 13)).frame(width: 30, height: 24)
            }
            .buttonStyle(.borderless)
            .help("Quit Xenon Doctor (Cmd-Q)")
            .accessibilityLabel("Quit Xenon Doctor")
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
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
                Text(snap?.severity.word ?? "checking")
                    .font(.system(size: prefs.size(12), weight: .semibold))
                    .foregroundStyle(snap.map { $0.severity.swiftColor } ?? .secondary)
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

/// A slow fade in and out, only while the view is on screen.
struct Breathing: ViewModifier {
    @State private var dim = false
    func body(content: Content) -> some View {
        content.opacity(dim ? 0.3 : 1)
            .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dim = true } }
    }
}
