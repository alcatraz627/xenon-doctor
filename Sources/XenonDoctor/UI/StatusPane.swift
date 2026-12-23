import AppKit
import SwiftUI

/// The Status tab: everything a game session depends on, drawn as the chain it is. The
/// radio, the pad and Steam hang on one cable that splits to the three games. A break
/// shows where it is, with the button that mends it, and nothing past it is lit.
final class StatusPane {
    var onRepair: ((RepairKind) -> Void)?
    var onCheckNow: (() -> Void)?

    let model = StatusModel()
    private lazy var host: NSView = {
        model.onRepair = { [weak self] in self?.onRepair?($0) }
        model.onCheckNow = { [weak self] in self?.onCheckNow?() }
        let h = NSHostingView(rootView: StatusView(model: model))
        h.sizingOptions = []   // the tab fits the window, never the other way round
        return h
    }()

    func scrollView() -> NSView { host }

    /// Before the first complete read (`snap` nil) every row whose probe has answered
    /// (`arrived`) shows for real and the rest are skeletons. `checking` means a later read
    /// has run past half a second; the rows stay and only the foot says so.
    func update(_ snap: ChainSnapshot?, busy: RepairKind?, arrived: [Link: LinkState] = [:], checking: Bool = false) {
        var rows = arrived
        if let snap { rows = Dictionary(snap.links.map { ($0.link, $0) }, uniquingKeysWith: { a, _ in a }) }
        // Most reads find what the last one found, and then only the time of reading moves.
        let next = StatusModel.Shown(rows: rows, complete: snap != nil, playing: snap?.playing == true, busy: busy)
        if next != model.shown { withAnimation(model.shown.rows.isEmpty ? nil : Motion.move) { model.shown = next } }
        let foot = StatusModel.Foot(readAt: snap?.takenAt, checking: checking)
        if foot != model.foot.now { model.foot.now = foot }
    }
}

final class StatusModel: ObservableObject {
    struct Shown: Equatable {
        var rows: [Link: LinkState] = [:]
        var complete = false
        var playing = false
        var busy: RepairKind?
    }
    struct Foot: Equatable { var readAt: Date?, checking = false }
    /// Kept apart from the rows, so the time of a read redraws one line and not the chain.
    final class FootModel: ObservableObject { @Published var now = Foot() }

    @Published var shown = Shown()
    /// The link under the pointer; the chain lights up to it.
    @Published var over: Link?
    let foot = FootModel()
    var onRepair: (RepairKind) -> Void = { _ in }
    var onCheckNow: () -> Void = {}

    /// Everything the games share is fine, so a press reaches the game in play.
    var through: Bool { Link.shared.allSatisfy { shown.rows[$0]?.ok == true } }

    /// Whether `link` is on the way from the radio to what the pointer is over.
    func lit(_ link: Link) -> Bool {
        guard let over else { return false }
        if link == over { return true }
        return !link.isGame && (over.isGame || Link.shared.firstIndex(of: link)! < Link.shared.firstIndex(of: over)!)
    }
}

extension Link {
    /// The three every game needs, in the order the pad's presses pass them.
    static let shared: [Link] = [.radio, .pad, .steam]
    static let games: [Link] = allCases.filter(\.isGame)

    /// How the pad reaches this game, in a few words.
    var reach: String? {
        switch Game.forLink(self)?.path {
        case .sdl: return "Reads the pad itself"
        case .gameController: return "Reads it through macOS"
        case .keyMapper: return "Gets keys from this app"
        case nil: return nil
        }
    }
}

struct StatusView: View {
    @ObservedObject var model: StatusModel
    @ObservedObject var prefs = Prefs.shared

    private var disc: CGFloat { prefs.size(44) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Link.shared, id: \.self) { link in
                    NodeRow(model: model, link: link, disc: disc)
                }
                Fork(model: model, disc: disc).frame(height: 24)
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Link.games, id: \.self) { GameTile(model: model, link: $0) }
                }
                .fixedSize(horizontal: false, vertical: true)
                if model.shown.playing {
                    HStack(spacing: 9) {
                        BreathingDot().frame(width: 18, height: 18)
                        Text(ChainSnapshot.playingLine).font(.system(size: prefs.size(15), weight: .semibold, design: .rounded))
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                    .transition(.opacity)
                }
                ForEach(Link.games.compactMap { model.shown.rows[$0] }.filter { $0.repair != nil || $0.hint != nil }, id: \.link) { s in
                    Trouble(model: model, state: s, named: true).modifier(Wash(state: s, lit: model.over == s.link))
                        .padding(.top, 10)
                        .transition(.opacity)
                }
                StatusFoot(model: model, foot: model.foot).padding(.top, 14)
            }
            .padding(.horizontal, 26).padding(.vertical, 16)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// The coloured ground behind a row in trouble, or the light one under the pointer.
private struct Wash: ViewModifier {
    let state: LinkState?
    let lit: Bool

    func body(content: Content) -> some View {
        let wrong = state.map { $0.severity > .unknown } ?? false
        let tint = wrong ? Color(nsColor: state!.severity.color) : .primary
        content
            .padding(.horizontal, 12).padding(.vertical, wrong ? 11 : 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(wrong ? (lit ? 0.19 : 0.13) : lit ? 0.07 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tint.opacity(wrong ? 0.45 : 0)))
            .animation(Motion.fast, value: lit)
    }
}

/// One shared link: its disc on the cable, the cable down to the next, and what it says.
private struct NodeRow: View {
    @ObservedObject var model: StatusModel
    @ObservedObject var prefs = Prefs.shared
    let link: Link
    let disc: CGFloat

    private var state: LinkState? { model.shown.rows[link] }
    private var next: Link? { Link.shared.firstIndex(of: link).flatMap { $0 + 1 < Link.shared.count ? Link.shared[$0 + 1] : nil } }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 0) {
                Disc(state: state, link: link, size: disc, lit: model.lit(link))
                Cable(flow: flow, lit: next.map(model.lit) ?? (model.over?.isGame == true),
                      runs: model.shown.playing ? Double(Link.shared.firstIndex(of: link)!) * Runner.pass : nil)
                    .frame(maxHeight: .infinity)
            }
            .frame(width: disc)
            words
                .frame(minHeight: disc - 14, alignment: .leading)
                .modifier(Wash(state: state, lit: model.over == link))
                .padding(.bottom, 18)
        }
        .fixedSize(horizontal: false, vertical: true)
        .onHover { model.over = $0 ? link : model.over == link ? nil : model.over }
    }

    private var flow: Cable.Flow {
        model.shown.complete ? .below(Link.shared.firstIndex(of: link)!, Link.shared.map { model.shown.rows[$0] }) : .unknown
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(link.title).font(.system(size: prefs.size(15), weight: .semibold))
                    if let state {
                        Text(Charge.without(state.detail)).font(.system(size: prefs.size(12))).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        SkeletonBar(width: link == .pad ? 190 : 130, height: prefs.size(9)).padding(.vertical, 3)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(state?.severity.word ?? "checking")
                Spacer(minLength: 0)
                if link == .pad, let state {
                    if let c = Charge(detail: state.detail) { BatteryView(charge: c, height: prefs.size(22)) }
                    PadPicture(on: !state.pads.isEmpty).frame(width: prefs.size(66), height: prefs.size(40)).padding(.vertical, -4)
                }
            }
            if let state, state.repair != nil || state.hint != nil { Trouble(model: model, state: state, named: false) }
        }
    }
}

/// What to do about a link: the sentence for a person, and the button.
private struct Trouble: View {
    @ObservedObject var model: StatusModel
    @ObservedObject var prefs = Prefs.shared
    let state: LinkState
    let named: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if named {
                (Text(state.link.title).fontWeight(.semibold) + Text("  \(state.detail)").foregroundStyle(.secondary))
                    .font(.system(size: prefs.size(13)))
            }
            if let h = state.hint {
                Text(h).font(.system(size: prefs.size(12))).foregroundStyle(state.ok ? .secondary : .primary)
                    .lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
            }
            RepairButtons(state: state, busy: model.shown.busy, size: 13, lit: model.over == state.link, press: model.onRepair)
        }
    }
}

/// The buttons for a link in trouble: the one that mends it, and below it the stronger one
/// when there is one, with what that does to everything else.
struct RepairButtons: View {
    @ObservedObject var prefs = Prefs.shared
    let state: LinkState, busy: RepairKind?
    let size: CGFloat
    var lit = false
    /// Where the panel says what the pointer is over; elsewhere a tooltip does.
    var hint: Binding<String> = .constant("")
    let press: (RepairKind) -> Void

    var body: some View {
        if let r = state.repair {
            HStack(spacing: 8) {
                Button { press(r) } label: { face(r) }
                    .buttonStyle(FixButton(tint: Color(nsColor: state.severity.color), lit: lit))
                    .modifier(Says(repair: r, busy: busy, hint: hint))
                working(r)
            }
        }
        if let more = state.second {
            // Side by side where there is width for it, as in the window; the panel stacks them.
            let row = size > 12 ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            row {
                Button { press(more.repair) } label: { face(more.repair).padding(.horizontal, 8).padding(.vertical, 5) }
                    .buttonStyle(SoftButton(lit: true)).fixedSize()
                    .modifier(Says(repair: more.repair, busy: busy, hint: hint))
                if busy == more.repair { HStack(spacing: 8) { working(more.repair) } } else {
                    Text(more.note).font(.system(size: prefs.size(size - 1.5))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func face(_ r: RepairKind) -> some View {
        Label(r.title, systemImage: r.symbol).font(.system(size: prefs.size(size), weight: .semibold))
    }

    @ViewBuilder private func working(_ r: RepairKind) -> some View {
        if busy == r {
            ProgressView().controlSize(size > 12 ? .small : .mini)
            Text(r.waitNote.map { "Working, \($0)" } ?? "Working").font(.system(size: prefs.size(size - 1))).foregroundStyle(.secondary)
        }
    }

    private struct Says: ViewModifier {
        let repair: RepairKind, busy: RepairKind?
        let hint: Binding<String>
        func body(content: Content) -> some View {
            content.disabled(busy != nil)
                .hoverHint(repair.goesThere ? "Opens where you finish this yourself" : "Then every row is read again", hint)
                .help(busy == nil ? "" : busy == repair ? "Running now" : "Wait for the other fix to finish")
        }
    }
}

extension RepairKind {
    var symbol: String {
        self == .restartBluetooth ? "arrow.triangle.2.circlepath" : goesThere ? "arrow.up.right.square" : "wrench.and.screwdriver.fill"
    }
}

/// A link's sign in a ring of its state's colour. A change of state sends out one ring.
struct Disc: View {
    let state: LinkState?
    let link: Link
    let size: CGFloat
    let lit: Bool
    /// Off for a game no press reaches, running or not: what is fine about it is grey, so
    /// that green on a game always means it can be played.
    var live = true
    @State private var ring = 1.0

    var body: some View {
        let tint = state.map { !live && $0.ok ? .gray : Color(nsColor: $0.severity.color) } ?? .gray
        let quiet = state == nil || state?.idle == true
        ZStack {
            Circle().strokeBorder(tint, lineWidth: 2).scaleEffect(1 + ring * 0.7).opacity((1 - ring) * 0.9)
            Circle().fill(tint.opacity(quiet ? 0.10 : 0.20))
            Circle().strokeBorder(tint.opacity(lit ? 1 : quiet ? 0.35 : 0.75), lineWidth: lit ? 2.5 : 1.5)
            Image(systemName: link.symbol).font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(tint.opacity(quiet && !lit ? 0.55 : 1))
        }
        .frame(width: size, height: size)
        .scaleEffect(lit && !Motion.still ? 1.07 : 1)
        .shadow(color: tint.opacity(lit ? 0.5 : 0), radius: 6)
        .animation(Motion.fast, value: lit)
        .onChange(of: state?.severity) { old, new in
            guard old != nil, new != nil, !Motion.still else { return }
            ring = 0
            withAnimation(.easeOut(duration: 0.5)) { ring = 1 }
        }
        // The colour is the state; the tooltip says it in words.
        .help(state.map { $0.ok ? ($0.idle ? "Nothing running" : "Fine") : $0.next.prefix(1).uppercased() + $0.next.dropFirst() } ?? "Checking")
        .accessibilityHidden(true)
    }
}

/// The cable between two links: lit when both ends are fine, parted where it is broken.
struct Cable: View {
    enum Flow: Equatable {
        case live, dead, unknown, broken(Color)

        /// What passes below the link at `i`: nothing past one that is not fine, and a
        /// break right before the first that is not.
        static func below(_ i: Int, _ chain: [LinkState?]) -> Flow {
            guard chain.indices.contains(i), chain[...i].allSatisfy({ $0 != nil }) else { return .unknown }
            guard chain[...i].allSatisfy({ $0?.ok == true }) else { return .dead }
            if i + 1 < chain.count, chain[i + 1]?.unread == true { return .unknown }
            if i + 1 < chain.count, let next = chain[i + 1], !next.ok { return .broken(Color(nsColor: next.severity.color)) }
            return .live
        }
    }
    let flow: Flow
    let lit: Bool
    /// When the light passes, or nil when none does.
    let runs: Double?
    static let width: CGFloat = 5

    var body: some View {
        ZStack {
            switch flow {
            case .live:
                Capsule().fill(Color.green.opacity(lit ? 1 : 0.55))
                if let runs { Runner(after: runs).clipShape(Capsule()) }
            case .dead, .unknown:
                Capsule().fill(Color.primary.opacity(lit ? 0.30 : 0.13))
            case .broken(let tint):
                VStack(spacing: 6) {
                    Capsule().fill(Color.green.opacity(lit ? 1 : 0.55))
                    Capsule().fill(tint.opacity(lit ? 1 : 0.75))
                }
            }
        }
        .frame(width: Cable.width)
        .padding(.vertical, 2)
        .animation(Motion.fast, value: lit)
        .animation(Motion.slow, value: flow)
        .accessibilityHidden(true)
    }
}

/// Where the cable leaves Steam and splits to the three games. The one in play is lit.
private struct Fork: View {
    @ObservedObject var model: StatusModel
    let disc: CGFloat

    var body: some View {
        GeometryReader { g in
            let step = (g.size.width + 10) / 3
            let mid = { (i: Int) in step * (CGFloat(i) + 0.5) - 5 }
            let style = StrokeStyle(lineWidth: Cable.width, lineCap: .round, lineJoin: .round)
            let through = model.through
            ZStack {
                Path { p in for i in 0..<3 { p.addPath(branch(to: mid(i), g.size.height)) } }
                    .stroke(Color(nsColor: .quaternaryLabelColor), style: style)
                ForEach(Array(Link.games.enumerated()), id: \.element) { i, link in
                    let up = through && model.shown.rows[link]?.inPlay == true && model.shown.rows[link]?.ok == true
                    branch(to: mid(i), g.size.height).stroke(up ? Color.green : .primary.opacity(0.45), style: style)
                        .opacity(model.over == link ? 1 : up ? 0.6 : 0)
                        .animation(Motion.fast, value: model.over)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func branch(to x: CGFloat, _ h: CGFloat) -> Path {
        Path { p in
            let from = disc / 2, bend: CGFloat = 8, y = h * 0.42, way: CGFloat = x > from ? 1 : -1
            p.move(to: CGPoint(x: from, y: 0))
            guard abs(x - from) > bend * 2 else { p.addLine(to: CGPoint(x: x, y: h - 4)); return }
            p.addLine(to: CGPoint(x: from, y: y - bend))
            p.addQuadCurve(to: CGPoint(x: from + bend * way, y: y), control: CGPoint(x: from, y: y))
            p.addLine(to: CGPoint(x: x - bend * way, y: y))
            p.addQuadCurve(to: CGPoint(x: x, y: y + bend), control: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x, y: h - 4))
        }
    }
}

/// One game at the end of the chain: its state and how the pad reaches it.
private struct GameTile: View {
    @ObservedObject var model: StatusModel
    @ObservedObject var prefs = Prefs.shared
    let link: Link

    var body: some View {
        let state = model.shown.rows[link], over = model.over == link
        let up = state?.ok == true && state?.inPlay == true && model.through
        let wrong = state.map { $0.severity > .unknown } ?? false
        let tint: Color = up ? .green : wrong ? Color(nsColor: state!.severity.color) : .primary
        VStack(spacing: 5) {
            Disc(state: state, link: link, size: prefs.size(40), lit: over, live: up)
            Text(link.title).font(.system(size: prefs.size(13), weight: .semibold))
            if let state {
                Text(state.detail).font(.system(size: prefs.size(11.5))).foregroundStyle(state.ok ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                SkeletonBar(width: 80, height: prefs.size(9)).padding(.vertical, 3)
            }
            if let reach = link.reach {
                Text(reach).font(.system(size: prefs.size(10.5))).foregroundStyle(over ? .secondary : .tertiary)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 8).padding(.vertical, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity((up || wrong ? 0.12 : 0.05) + (over ? 0.05 : 0))))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tint.opacity((up || wrong ? 0.45 : 0.08) + (over ? 0.15 : 0))))
        .animation(Motion.fast, value: over)
        .onHover { model.over = $0 ? link : model.over == link ? nil : model.over }
        .accessibilityElement(children: .combine)
    }
}

/// The pad as a small picture: lit when one is connected, a faint outline when not.
/// Plain shapes, not a `Canvas`, which brings in Metal and 100 MB for a moment.
struct PadPicture: View {
    let on: Bool

    var body: some View {
        ZStack {
            if on {
                Part { $0.addPath(PadShape.body().cgPath) }.fill(LinearGradient(colors: [Color(white: 0.36), Color(white: 0.17)], startPoint: .top, endPoint: .bottom))
                Part { p in for k in ["leftStick", "rightStick"] { Self.dot(p, k, 2.3) } }.fill(Color(white: 0.07))
                Part { p in for k in ["up", "down", "left", "right"] { Self.dot(p, k, 0.95) } }.fill(Color(white: 0.55))
                ForEach(PadShape.faceColors.keys.sorted(), id: \.self) { k in
                    Part { Self.dot($0, k, 1.15) }.fill(Color(nsColor: PadShape.faceColors[k]!))
                }
                Part { $0.addRoundedRect(in: CGRect(x: -1.9, y: 2.2, width: 3.8, height: 0.6), cornerWidth: 0.3, cornerHeight: 0.3) }.fill(Color(nsColor: PadShape.lightBar))
            } else {
                Part { $0.addPath(PadShape.body().cgPath) }.stroke(Color.primary.opacity(0.35), style: StrokeStyle(lineWidth: 1.4, dash: [3, 2.5]))
            }
        }
        .animation(Motion.slow, value: on)
        .accessibilityHidden(true)
    }

    private static func dot(_ p: CGMutablePath, _ key: String, _ d: CGFloat) {
        guard let a = PadShape.anchors[key] else { return }
        p.addEllipse(in: CGRect(x: a.x - d / 2, y: a.y - d / 2, width: d, height: d))
    }

    /// A path in the pad's own units, fitted to the view.
    private struct Part: Shape {
        let make: (CGMutablePath) -> Void
        func path(in r: CGRect) -> Path {
            let s = min(r.width / 17.6, r.height / 10.6), p = CGMutablePath()
            make(p)
            return Path(p).applying(CGAffineTransform(a: s, b: 0, c: 0, d: -s, tx: r.midX, ty: r.midY - 1.3 * s))
        }
    }
}

/// When the rows were read, or what the read is still waiting on.
private struct StatusFoot: View {
    @ObservedObject var model: StatusModel
    @ObservedObject var foot: StatusModel.FootModel
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        HStack(spacing: 8) {
            if let at = foot.now.readAt, !foot.now.checking {
                Text("Checked \(Ago.text(at))  ·  Xenon Doctor \(Updater.currentVersion)").foregroundStyle(.tertiary)
                    .help("Rows read \(Ago.absolute(at))")
            } else {
                let waiting = Link.allCases.filter { model.shown.rows[$0] == nil }.map(\.title)
                ProgressView().controlSize(.small).scaleEffect(0.8)
                Text(waiting.isEmpty ? "Checking" : "Waiting on " + waiting.joined(separator: ", ")).foregroundStyle(.secondary)
            }
            Spacer()
            Button { model.onCheckNow() } label: {
                Label("Check now", systemImage: "arrow.clockwise").padding(.horizontal, 8).padding(.vertical, 4)
            }
            .buttonStyle(SoftButton())
            .help("Read every row again")
        }
        .font(.system(size: prefs.size(11)))
        .frame(height: prefs.size(24))   // the same height either way, so nothing shifts
    }
}

/// A grey bar where words will go. It pulses unless the Mac asks for less motion.
struct SkeletonBar: View {
    let width: CGFloat, height: CGFloat
    @State private var dim = false

    var body: some View {
        RoundedRectangle(cornerRadius: 4).fill(.quaternary).frame(width: width, height: height).opacity(dim ? 0.4 : 1)
            .onAppear {
                guard !Motion.still else { return }
                withAnimation(Motion.breathe) { dim = true }
            }
            .accessibilityHidden(true)
    }
}
