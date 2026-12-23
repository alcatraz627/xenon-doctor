import AppKit
import ClaudeMacKit
import Combine

/// Keeps the desktop widget's file up to date, and reads the chain again when its button
/// asks. It repairs nothing: a repair is a button in the app, where the person sees it run.
@MainActor
final class DesktopWidget {
    private let host = WidgetHost(folder: "XenonDoctor")
    private var feed: AnyCancellable?

    init?(model: XenonModel) {
        guard Bundle.main.bundlePath.hasSuffix(".app") else { return nil }
        host.start()
        host.on("CheckAgain") { [weak model] in model?.onCheckNow() }
        feed = model.$snapshot.sink { [weak self] snap in
            guard let self, let snap else { return }
            let s = Self.state(of: snap)
            self.host.publish(s, headline: s.headline)
        }
    }

    static func state(of snap: ChainSnapshot) -> PadState {
        let worst = snap.worst
        func level(_ s: Severity) -> Int { [.fine: 0, .fixable: 1, .needsYou: 2, .unknown: 3][s]! }
        return PadState(
            word: snap.playing ? "Playing" : snap.title, level: level(snap.severity), playing: snap.playing,
            trouble: worst.map { "\($0.link.title): \($0.detail)" },
            pads: Pads.known.map { p in
                let on = LivePads.on(snap, p)
                return .init(mark: p.mark, on: on != nil, battery: on?.charge.map { Double($0.percent) / 100 })
            },
            rows: Link.allCases.map { l in
                let s = snap.state(l)
                return .init(title: l.title, symbol: l.symbol, level: level(s?.severity ?? .unknown), idle: s?.idle ?? true)
            })
    }
}
