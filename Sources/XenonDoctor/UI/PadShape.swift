import AppKit

/// The pad's outline and the signs on its buttons, shared by the 3D pad in the tester and
/// the flat one in the map, so the two are the same pad. Units are the scene's: the body
/// is about 17 wide, with its middle near (0, -1).
enum PadShape {
    static let faceColors: [String: NSColor] = [
        "triangle": NSColor(srgbRed: 0.25, green: 0.84, blue: 0.65, alpha: 1), "circle": NSColor(srgbRed: 1.00, green: 0.38, blue: 0.40, alpha: 1),
        "cross": NSColor(srgbRed: 0.45, green: 0.66, blue: 1.00, alpha: 1), "square": NSColor(srgbRed: 0.97, green: 0.52, blue: 0.80, alpha: 1),
    ]
    static let lightBar = NSColor(srgbRed: 0.25, green: 0.52, blue: 1.0, alpha: 1)

    /// Where each control sits, for the map's lines and the pointer.
    static let anchors: [String: CGPoint] = [
        "L2": CGPoint(x: -5.3, y: 3.95), "L1": CGPoint(x: -5.3, y: 3.05), "R2": CGPoint(x: 5.3, y: 3.95), "R1": CGPoint(x: 5.3, y: 3.05),
        "up": CGPoint(x: -5.0, y: 1.5), "down": CGPoint(x: -5.0, y: -0.3), "left": CGPoint(x: -5.9, y: 0.6), "right": CGPoint(x: -4.1, y: 0.6),
        "triangle": CGPoint(x: 5.0, y: 1.7), "cross": CGPoint(x: 5.0, y: -0.5), "square": CGPoint(x: 3.9, y: 0.6), "circle": CGPoint(x: 6.1, y: 0.6),
        "leftStick": CGPoint(x: -2.4, y: -1.5), "rightStick": CGPoint(x: 2.4, y: -1.5), "L3": CGPoint(x: -2.4, y: -2.55), "R3": CGPoint(x: 2.4, y: -2.55),
        "touchpad": CGPoint(x: 0, y: 1.35), "share": CGPoint(x: -2.65, y: 1.75), "options": CGPoint(x: 2.65, y: 1.75), "ps": CGPoint(x: 0, y: -1.1),
    ]

    /// The body, seen from the front: flat top, two shoulders, two grips.
    static func body() -> NSBezierPath {
        // Each step is an end point and its two handles, down the right side from the top.
        let steps: [(CGPoint, CGPoint, CGPoint)] = [
            (CGPoint(x: 7.1, y: 2.75), CGPoint(x: 4.7, y: 3.25), CGPoint(x: 6.3, y: 3.3)),
            (CGPoint(x: 8.6, y: -2.6), CGPoint(x: 8.0, y: 2.1), CGPoint(x: 8.5, y: -0.4)),
            (CGPoint(x: 7.1, y: -6.2), CGPoint(x: 8.7, y: -4.6), CGPoint(x: 8.3, y: -6.0)),
            (CGPoint(x: 4.9, y: -4.2), CGPoint(x: 6.1, y: -6.4), CGPoint(x: 5.5, y: -5.4)),
            (CGPoint(x: 3.2, y: -3.35), CGPoint(x: 4.5, y: -3.55), CGPoint(x: 4.0, y: -3.35)),
        ]
        let p = NSBezierPath()
        func flip(_ q: CGPoint) -> CGPoint { CGPoint(x: -q.x, y: q.y) }
        let start = CGPoint(x: 3.4, y: 3.0)
        p.move(to: flip(start))
        p.line(to: start)
        for s in steps { p.curve(to: s.0, controlPoint1: s.1, controlPoint2: s.2) }
        p.line(to: flip(steps.last!.0))
        for i in steps.indices.reversed() {
            p.curve(to: flip(i == 0 ? start : steps[i - 1].0), controlPoint1: flip(steps[i].2), controlPoint2: flip(steps[i].1))
        }
        p.close()
        return p
    }

    /// One arm of the D-pad around (0, 0), its point towards the middle of the cross.
    static func arm(_ key: String) -> NSBezierPath {
        let p = NSBezierPath()
        for (i, q) in [CGPoint(x: -0.42, y: 0.55), CGPoint(x: 0.42, y: 0.55), CGPoint(x: 0.42, y: -0.2), CGPoint(x: 0, y: -0.62), CGPoint(x: -0.42, y: -0.2)].enumerated() {
            if i == 0 { p.move(to: q) } else { p.line(to: q) }
        }
        p.close()
        let turn: CGFloat = ["up": 0, "left": 90, "down": 180, "right": 270][key] ?? 0
        p.transform(using: AffineTransform(rotationByDegrees: turn))
        return p
    }

    /// The sign on a face button around (0, 0), as an outline that can be filled.
    static func sign(_ key: String, size r: CGFloat, line: CGFloat) -> NSBezierPath {
        let p = CGMutablePath()
        switch key {
        case "triangle":
            p.addLines(between: [CGPoint(x: 0, y: r), CGPoint(x: r * 0.9, y: -r * 0.6), CGPoint(x: -r * 0.9, y: -r * 0.6)])
            p.closeSubpath()
        case "circle": p.addEllipse(in: CGRect(x: -r * 0.88, y: -r * 0.88, width: r * 1.76, height: r * 1.76))
        case "cross":
            let d = r * 0.72
            p.addLines(between: [CGPoint(x: -d, y: -d), CGPoint(x: d, y: d)])
            p.addLines(between: [CGPoint(x: -d, y: d), CGPoint(x: d, y: -d)])
        default: p.addRect(CGRect(x: -r * 0.74, y: -r * 0.74, width: r * 1.48, height: r * 1.48))
        }
        return NSBezierPath(cgPath: p.copy(strokingWithWidth: line, lineCap: .round, lineJoin: .round, miterLimit: 4).normalized())
    }
}
