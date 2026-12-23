import SwiftUI
import WidgetKit

/// Draws the widget to pictures, in each state, dark and light.
@main
struct Preview {
    @MainActor static func main() {
        let out = CommandLine.arguments.dropFirst().first ?? "."
        let cost = AppCost(id: "a", name: "Xenon Doctor", cpu: 0.004, mem: 71, hours: [.init(h: 1, c: 14, w: 0, s: 3600)])
        let links = [("Bluetooth", "antenna.radiowaves.left.and.right"), ("Controller", "gamecontroller.fill"), ("Steam", "square.stack.3d.up.fill"),
                     ("Stardew Valley", "leaf.fill"), ("Factorio", "gearshape.2.fill"), ("Undertale", "heart.fill")]
        func rows(_ bad: [Int: Int], idle: Set<Int>) -> [PadState.Row] {
            links.enumerated().map { .init(title: $1.0, symbol: $1.1, level: bad[$0] ?? 0, idle: idle.contains($0)) }
        }
        let on = PadState.Pad(mark: "SQUARE", on: true, battery: 0.85), low = PadState.Pad(mark: "CIRCLE", on: true, battery: 0.12), away = PadState.Pad(mark: "CIRCLE", on: false)
        let all: [(String, PadState?)] = [
            ("playing", .init(word: "Playing", level: 0, playing: true, trouble: nil, pads: [on, low], rows: rows([:], idle: [4, 5]))),
            ("fine", .init(word: "All fine", level: 0, playing: false, trouble: nil, pads: [on, away], rows: rows([:], idle: [2, 3, 4, 5]))),
            ("unread", .init(word: "Waiting for Steam", level: 3, playing: false, trouble: "Steam: running (last read 9:41 PM)", pads: [on, away], rows: rows([2: 3], idle: [3, 4, 5]))),
            ("fix", .init(word: "Press PS on SQUARE", level: 1, playing: false, trouble: "Controller: paired, not connected", pads: [.init(mark: "SQUARE", on: false), away], rows: rows([1: 1], idle: [3, 4, 5]))),
            ("you", .init(word: "Turn Bluetooth off and on", level: 2, playing: false, trouble: "Bluetooth: not answering", pads: [.init(mark: "SQUARE", on: false), away], rows: rows([0: 2, 1: 2], idle: [3, 4, 5]))),
            ("none", nil)]
        for (n, s) in all { WidgetShots.draw(n, [.systemSmall, .systemMedium], to: out) { PadsView(family: $0, entry: .init(date: Date(), state: s, cost: cost)) } }
    }
}
