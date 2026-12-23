import AppKit
import ClaudeMacKit
import SwiftUI

/// The picture behind the app's name: the four shapes on a pad's buttons,
/// floating. As many are in colour as the pad's battery is full, and they float
/// faster while a game is played. They light up near the pointer and get out of
/// its way.
struct PadShapes: NSViewRepresentable {
    /// 0 to 1, or nil when no pad says.
    let battery: Double?
    let playing: Bool
    /// How far from the left there are words in front; the shapes fade behind them.
    var words: CGFloat = 0

    func makeNSView(context: Context) -> PadShapesView { PadShapesView() }
    func updateNSView(_ v: PadShapesView, context: Context) { v.show(battery: battery, playing: playing, words: words) }
}

final class PadShapesView: SettingsKit.BannerView {
    /// `spot` is moved by the pointer and `shape`, inside it, floats. Kept
    /// apart so neither movement interrupts the other.
    private struct Piece { let spot = CALayer(), shape = CAShapeLayer() }
    private var pieces: [Piece] = []
    private var battery: Double?, playing = false, words: CGFloat = 0

    func show(battery b: Double?, playing p: Bool, words w: CGFloat) {
        guard b != battery || p != playing || w != words else { return }
        let restart = p != playing
        (battery, playing, words) = (b, p, w)
        refresh(restart: restart)
    }

    private var side: CGFloat { bounds.height * 0.27 }
    /// The same scatter every time: two loose rows, no two shapes touching.
    private func home(_ i: Int) -> CGPoint {
        let column = CGFloat(i) + 0.5, wide = bounds.width / CGFloat(max(pieces.count, 1))
        let drop = sin(CGFloat(i) * 2.4) * 0.07
        return CGPoint(x: column * wide, y: bounds.height * ((i % 2 == 0 ? 0.70 : 0.30) + drop))
    }
    private func inColour(_ i: Int) -> Bool { Double(i) < (battery ?? 0) * Double(pieces.count) }
    private func dim(_ i: Int) -> Float { (inColour(i) ? 0.30 : 0.12) * (home(i).x - side < words ? 0.35 : 1) }

    private func tint(_ i: Int) -> NSColor {
        [NSColor.systemGreen, .systemRed, .systemBlue, .systemPink][i % 4]
    }
    /// Triangle, circle, cross and square, drawn around the middle.
    private func outline(_ i: Int) -> CGPath {
        let r = side / 2, p = CGMutablePath()
        switch i % 4 {
        case 0:
            p.addLines(between: [CGPoint(x: 0, y: r), CGPoint(x: r * 0.92, y: -r * 0.62), CGPoint(x: -r * 0.92, y: -r * 0.62)])
            p.closeSubpath()
        case 1: p.addEllipse(in: CGRect(x: -r * 0.88, y: -r * 0.88, width: r * 1.76, height: r * 1.76))
        case 2:
            let d = r * 0.74
            p.addLines(between: [CGPoint(x: -d, y: -d), CGPoint(x: d, y: d)])
            p.addLines(between: [CGPoint(x: -d, y: d), CGPoint(x: d, y: -d)])
        default: p.addRect(CGRect(x: -r * 0.76, y: -r * 0.76, width: r * 1.52, height: r * 1.52))
        }
        return p
    }

    override func place() {
        let n = max(Int(bounds.width / (side * 1.25)), 4)
        while pieces.count < n {
            let one = Piece()
            one.spot.addSublayer(one.shape)
            stage.addSublayer(one.spot)
            pieces.append(one)
        }
        while pieces.count > n { pieces.removeLast().spot.removeFromSuperlayer() }
        for (i, one) in pieces.enumerated() {
            one.spot.position = home(i)
            one.spot.opacity = dim(i)
            one.shape.path = outline(i)
            one.shape.fillColor = nil
            one.shape.strokeColor = (inColour(i) ? tint(i) : .labelColor).cgColor
            one.shape.lineWidth = side * 0.13
            (one.shape.lineJoin, one.shape.lineCap) = (.round, .round)
        }
    }

    override func move() {
        for (i, one) in pieces.enumerated() {
            let pace = (playing ? 3.2 : 9) * (1 + 0.12 * Double(i % 5)), r = side * 0.24
            let float = CAKeyframeAnimation(keyPath: "position")
            float.path = CGPath(ellipseIn: CGRect(x: -r, y: -r * 0.8, width: r * 2, height: r * 1.6), transform: nil)
            float.calculationMode = .paced
            let sway = CABasicAnimation(keyPath: "transform.rotation.z")
            (sway.fromValue, sway.toValue, sway.autoreverses) = (-0.22, 0.22, true)
            sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for a in [float, sway] as [CAPropertyAnimation] {
                (a.duration, a.timeOffset) = (a === float ? pace : pace * 0.6, Double(i) * 1.3)
                (a.repeatCount, a.isRemovedOnCompletion) = (.infinity, false)
                one.shape.add(a, forKey: a.keyPath)
            }
        }
    }

    override func pointer(at point: CGPoint?) {
        let reach = side * 2.6
        for (i, one) in pieces.enumerated() {
            let base = home(i)
            var to = base, near: CGFloat = 0
            if let point {
                let dx = base.x - point.x, dy = base.y - point.y, d = max(hypot(dx, dy), 1)
                near = max(0, 1 - d / reach)
                to = CGPoint(x: base.x + dx / d * near * side * 0.9, y: base.y + dy / d * near * side * 0.9)
            }
            CATransaction.begin()
            CATransaction.setAnimationDuration(point == nil ? 0.7 : 0.22)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
            one.spot.position = to
            one.spot.opacity = dim(i) + (1 - dim(i)) * Float(near)
            CATransaction.commit()
        }
    }
}
