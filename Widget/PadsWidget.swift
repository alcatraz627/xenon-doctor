import AppIntents
import SwiftUI
import WidgetKit

// The desktop widget: both pads, each with its battery, the chain to the games, and the
// one thing wrong. The app writes the file it reads, only when something changed.

let app = "dev.xenondoctor.menubar"

struct CheckAgain: AppIntent {
    static let title: LocalizedStringResource = "Check again"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { await WidgetWord.send("CheckAgain", to: app); return .result() }
}

struct PadsEntry: TimelineEntry {
    let date: Date
    var state: PadState?
    var cost: AppCost?
    static func now() -> PadsEntry {
        PadsEntry(date: Date(), state: WidgetFiles.state("XenonDoctor", as: PadState.self, while: app)?.value, cost: WidgetFiles.cost(of: app))
    }
}

struct PadsProvider: TimelineProvider {
    func placeholder(in context: Context) -> PadsEntry { PadsEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (PadsEntry) -> Void) { completion(.now()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<PadsEntry>) -> Void) {
        completion(Timeline(entries: [.now()], policy: .after(Date().addingTimeInterval(900))))
    }
}

private func colour(_ level: Int) -> Color { [.green, .orange, .red, .gray][min(max(level, 0), 3)] }

/// A pad's pencil mark in its battery: the ring is as full as the charge. A pad that is
/// away is a dashed ring, so it reads without colour.
private struct PadRing: View {
    let pad: PadState.Pad, side: CGFloat
    var body: some View {
        let low = (pad.battery ?? 1) < 0.2
        ZStack {
            if pad.on {
                Circle().stroke(Color.primary.opacity(0.1), lineWidth: 5)
                Circle().trim(from: 0, to: pad.battery ?? 1).stroke(low ? Color.red : .green, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            } else {
                Circle().stroke(Color.primary.opacity(0.22), style: StrokeStyle(lineWidth: 2, dash: [3, 4]))
            }
            mark.stroke(pad.on ? Color.primary : Color.secondary, style: StrokeStyle(lineWidth: 2.4, lineJoin: .round))
                .frame(width: side * 0.3, height: side * 0.3)
        }
        .padding(2.5).frame(width: side, height: side)
    }
    private var mark: AnyShape {
        switch pad.mark.uppercased() {
        case "SQUARE": return AnyShape(RoundedRectangle(cornerRadius: 1.5))
        case "CIRCLE": return AnyShape(Circle())
        default: return AnyShape(Capsule())
        }
    }
}

extension WidgetBrand {
    /// The four button shapes, afloat, as in Settings.
    static let app = WidgetBrand(name: "Xenon Doctor", tint: Color(red: 0.36, green: 0.42, blue: 0.95)) { c, size in
        func at(_ x: Double, _ y: Double, _ side: Double) -> CGRect { CGRect(x: size.width - x - side / 2, y: y - side / 2, width: side, height: side) }
        let line = StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
        c.stroke(Path(ellipseIn: at(9, 44, 9)), with: .color(.red), style: line)
        c.stroke(Path(roundedRect: at(28, 45, 8), cornerRadius: 1.5), with: .color(.pink), style: line)
        let t = at(48, 9, 9), x = at(68, 8, 7)
        c.stroke(Path { $0.move(to: CGPoint(x: t.midX, y: t.minY)); $0.addLine(to: CGPoint(x: t.maxX, y: t.maxY)); $0.addLine(to: CGPoint(x: t.minX, y: t.maxY)); $0.closeSubpath() }, with: .color(.green), style: line)
        c.stroke(Path { $0.move(to: x.origin); $0.addLine(to: CGPoint(x: x.maxX, y: x.maxY)); $0.move(to: CGPoint(x: x.maxX, y: x.minY)); $0.addLine(to: CGPoint(x: x.minX, y: x.maxY)) }, with: .color(.blue), style: line)
    }
}

struct PadsView: View {
    let family: WidgetFamily
    let entry: PadsEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let s = entry.state {
                WidgetHead(word: s.word, color: colour(s.level), at: nil)
                if family == .systemSmall { small(s) } else { wide(s) }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "gamecontroller").font(.system(size: 24)).foregroundStyle(.tertiary)
                    Text("Xenon Doctor is not running").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .widget(of: .app)
    }

    private func pad(_ p: PadState.Pad, _ side: CGFloat) -> some View {
        VStack(spacing: 3) {
            PadRing(pad: p, side: side)
            Text(p.on ? p.battery.map { "\(Int(($0 * 100).rounded()))%" } ?? "On" : "Away")
                .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(p.on ? .primary : .secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(p.mark.capitalized) pad, \(p.on ? p.battery.map { "\(Int($0 * 100)) percent" } ?? "connected" : "away")")
    }

    private func small(_ s: PadState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) { ForEach(s.pads.prefix(2)) { pad($0, s.trouble == nil ? 50 : 42) } }.frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            if let t = s.trouble { Text(t).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
            else { chain(s, 14) }
        }
    }

    private func wide(_ s: PadState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 16) {
                HStack(spacing: 12) { ForEach(s.pads.prefix(2)) { pad($0, 54) } }
                VStack(alignment: .leading, spacing: 8) {
                    chain(s, 17)
                    Text(s.trouble ?? (s.playing ? "Choppa da Wood (enjoy the game)" : "Ready when you are"))
                        .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                WidgetButton(intent: CheckAgain(), symbol: "arrow.clockwise", says: "Check again", title: "Check again")
                WidgetFoot(cost: entry.cost)
            }
        }
    }

    /// Bluetooth to pad to Steam to the games. A broken link has a cross on it.
    private func chain(_ s: PadState, _ side: CGFloat) -> some View {
        HStack(spacing: 3) {
            ForEach(s.rows) { r in
                Image(systemName: r.symbol).font(.system(size: side * 0.62, weight: .semibold))
                    .foregroundStyle(r.level > 0 ? colour(r.level) : r.idle ? Color.secondary.opacity(0.55) : .green)
                    .frame(width: side + 4, height: side + 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill((r.level > 0 ? colour(r.level) : r.idle ? .secondary : .green).opacity(0.14)))
                    .overlay(alignment: .topTrailing) {
                        if r.level > 0 { Image(systemName: r.level == 3 ? "questionmark.circle.fill" : "xmark.circle.fill").font(.system(size: 7.5)).foregroundStyle(colour(r.level)).offset(x: 2, y: -2) }
                    }
                    .accessibilityLabel("\(r.title), \(r.level == 0 ? "fine" : r.level == 3 ? "not known" : "needs a look")")
            }
        }
    }
}

struct Sized: View {
    @Environment(\.widgetFamily) private var family
    let entry: PadsEntry
    var body: some View { PadsView(family: family, entry: entry) }
}

struct PadsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "\(app).pads", provider: PadsProvider()) { Sized(entry: $0) }
            .configurationDisplayName("Pads")
            .description("Both controllers, their batteries, and the one thing wrong.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

#if !WIDGET_PREVIEW
@main
struct XenonWidgets: WidgetBundle {
    var body: some Widget { PadsWidget() }
}
#endif
