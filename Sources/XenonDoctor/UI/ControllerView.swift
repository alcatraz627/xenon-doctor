import AppKit
import SceneKit

/// A solid 3D model of the pad. Its parts move the way the real ones do: buttons sink and
/// light, sticks lean, triggers swing by how far they are pulled. The part under the
/// pointer lifts and says its name, and a click presses it. Dragging orbits the camera
/// (SceneKit's own control, with inertia), scrolling zooms, double-click re-centres.
///
/// Nothing is drawn between changes: SceneKit only renders when a part has moved.
final class ControllerView: SCNView {
    var readings = PadReadings()
    /// The part under the pointer, or nil. Told on every change.
    var onHover: ((String?) -> Void)?
    /// Parts someone outside points at: a line of the checklist, or what to press to connect.
    var hinted = Set<String>() { didSet { if hinted != oldValue { apply() } } }

    /// A part that moves: where it rests, which way it goes when pressed, and what lights.
    private struct Part {
        let node: SCNNode, home: SCNVector3, sink: CGFloat
        let skins: [SCNMaterial], glow: NSColor
    }
    private var parts: [String: Part] = [:]
    private var fills: [String: SCNNode] = [:]
    private var shell = SCNMaterial(), bar = SCNMaterial()
    private let barLight = SCNLight()
    private let body = SCNNode()
    private let cameraNode = SCNNode()
    private let label = PadLabel()
    private(set) var hovered: String?
    private var held: String?
    private let depth: CGFloat = 2.4
    private var face: CGFloat { depth / 2 }

    /// Everything the picture depends on. Equal to the last one means nothing to draw.
    private struct Pose: Equatable {
        var on = false, lit = Set<String>(), hinted = Set<String>(), hovered: String?
        var sticks: [CGPoint] = [.zero, .zero], triggers: [Float] = [0, 0]
    }
    private var shown: Pose?

    override init(frame: NSRect, options: [String: Any]? = nil) {
        super.init(frame: frame, options: options)
        scene = buildScene()
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        preferredFramesPerSecond = 60
        allowsCameraControl = true
        defaultCameraController.interactionMode = .orbitTurntable
        defaultCameraController.inertiaEnabled = true
        defaultCameraController.maximumVerticalAngle = 80
        defaultCameraController.minimumVerticalAngle = -20
        autoenablesDefaultLighting = false
        pointOfView = cameraNode
        defaultCameraController.target = SCNVector3(0, -1, 0)
        addSubview(label)
        label.isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas where t.owner === self { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) {
        held = nil   // the pointer only moves freely with no button down
        point(at: part(at: convert(event.locationInWindow, from: nil)))
    }
    override func mouseExited(with event: NSEvent) { held = nil; point(at: nil) }
    override func mouseDragged(with event: NSEvent) { release(); super.mouseDragged(with: event) }
    override func mouseUp(with event: NSEvent) { release(); super.mouseUp(with: event) }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { resetCamera(); return }
        held = part(at: convert(event.locationInWindow, from: nil))
        apply()
        super.mouseDown(with: event)
    }
    private func release() { if held != nil { held = nil; apply() } }

    /// The part drawn at a point of the view, or nil for the body and the space around it.
    func part(at p: CGPoint) -> String? {
        var n = hitTest(p, options: [.searchMode: SCNHitTestSearchMode.closest.rawValue]).first?.node
        while let node = n {
            if let name = node.name, parts[name] != nil { return name }
            n = node.parent
        }
        return nil
    }

    /// Where a part is drawn, in the view.
    func place(of key: String) -> CGPoint? {
        guard let n = parts[key]?.node else { return nil }
        let (a, b) = n.boundingBox
        let p = projectPoint(n.convertPosition(SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2, b.z), to: nil))
        return CGPoint(x: p.x, y: p.y)
    }

    func point(at key: String?) {
        guard key != hovered else { apply(); return }
        hovered = key
        onHover?(key)
        apply()
        placeLabel()
    }

    /// The name goes in the clear space between the grips, where it covers no button.
    private func placeLabel() {
        guard let key = hovered else { label.isHidden = true; return }
        label.show(KeyMaps.name(key), tint: PadShape.faceColors[key])
        let s = label.fittingSize
        label.frame = NSRect(x: ((bounds.width - s.width) / 2).rounded(), y: (bounds.height * 0.16).rounded(), width: s.width, height: s.height)
        label.isHidden = false
    }

    private func resetCamera() {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = Motion.still ? 0 : 0.4
        aim()
        pointOfView = cameraNode
        SCNTransaction.commit()
        label.isHidden = true
    }

    private func aim() {
        cameraNode.position = SCNVector3(0, -10.5, 22.5)
        cameraNode.look(at: SCNVector3(0, -0.9, 0))
    }

    // MARK: scene

    private func skin(_ color: NSColor, rough: CGFloat = 0.42, metal: CGFloat = 0.05) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.roughness.contents = rough
        m.metalness.contents = metal
        m.emission.intensity = 0
        return m
    }

    @discardableResult
    private func add(_ g: SCNGeometry, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, to parent: SCNNode? = nil, _ m: SCNMaterial) -> SCNNode {
        g.materials = [m]
        let n = SCNNode(geometry: g)
        n.position = SCNVector3(x, y, z)
        (parent ?? body).addChildNode(n)
        return n
    }

    /// A disc lying on the face, its flat side towards the player.
    private func disc(_ r: CGFloat, _ h: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, to parent: SCNNode? = nil, _ m: SCNMaterial) {
        add(SCNCylinder(radius: r, height: h), x, y, z, to: parent, m).eulerAngles.x = .pi / 2
    }

    private func slab(_ p: NSBezierPath, _ thick: CGFloat, chamfer: CGFloat) -> SCNShape {
        p.flatness = 0.012   // SceneKit makes polygons of a curve at this step
        let s = SCNShape(path: p, extrusionDepth: thick)
        s.chamferRadius = chamfer
        let round = NSBezierPath()
        round.flatness = 0.02
        round.move(to: CGPoint(x: 0, y: 1))
        round.curve(to: CGPoint(x: 1, y: 0), controlPoint1: CGPoint(x: 0.55, y: 1), controlPoint2: CGPoint(x: 1, y: 0.55))
        s.chamferProfile = round
        return s
    }

    private func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, size: CGFloat, white: CGFloat = 0.8, to parent: SCNNode? = nil) {
        let t = SCNText(string: s, extrusionDepth: 0.01)
        t.font = NSFont.systemFont(ofSize: size, weight: .semibold)
        t.flatness = 0.02
        let n = add(t, x, y, z, to: parent, skin(NSColor(white: white, alpha: 1), rough: 0.7))
        let (a, b) = t.boundingBox
        n.pivot = SCNMatrix4MakeTranslation((a.x + b.x) / 2, (a.y + b.y) / 2, 0)
    }

    /// Registers a moving part made of whatever `make` puts in its node.
    private func part(_ key: String, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, sink: CGFloat = 0.2, glow: NSColor = .white, _ make: (SCNNode) -> [SCNMaterial]) {
        let n = SCNNode()
        n.name = key
        n.position = SCNVector3(x, y, z)
        body.addChildNode(n)
        let skins = make(n)
        for m in skins { m.emission.contents = glow }
        parts[key] = Part(node: n, home: n.position, sink: sink, skins: skins, glow: glow)
    }

    private func buildScene() -> SCNScene {
        let scene = SCNScene()
        scene.lightingEnvironment.contents = ControllerView.room()
        scene.lightingEnvironment.intensity = 1.5
        let dark = NSColor(white: 0.045, alpha: 1), key = NSColor(white: 0.13, alpha: 1), accent = NSColor.controlAccentColor
        let at = PadShape.anchors

        shell = skin(NSColor(white: 0.12, alpha: 1), rough: 0.5)
        let hull = slab(PadShape.body(), depth, chamfer: 0.85)
        hull.materials = [shell]
        body.geometry = hull
        scene.rootNode.addChildNode(body)

        // Shoulders: the bumper stands in front of the trigger, which swings on its back edge.
        for (side, x) in [("L", at["L1"]!.x), ("R", at["R1"]!.x)] {
            part("\(side)2", x, 4.0, -0.75, sink: 0, glow: accent) { n in
                let m = skin(key)
                add(SCNBox(width: 2.9, height: 1.5, length: 1.7, chamferRadius: 0.42), 0, 0.15, 0.55, to: n, m)
                // How far it is pulled, as a strip that grows from the middle.
                let f = skin(.black)
                f.emission.contents = accent
                f.emission.intensity = 1
                let strip = add(SCNBox(width: 2.2, height: 0.14, length: 0.06, chamferRadius: 0.03), 0, 0.62, 1.40, to: n, f)
                strip.scale.x = 0.001
                fills["\(side)2"] = strip
                text("\(side)2", 0, 0.2, 1.41, size: 0.5, to: n)
                return [m]
            }
            part("\(side)1", x, 3.24, 0.42, sink: 0.14, glow: accent) { n in
                let m = skin(key)
                add(SCNBox(width: 3.1, height: 0.84, length: 1.1, chamferRadius: 0.28), 0, 0, 0, to: n, m)
                text("\(side)1", 0, 0.1, 0.56, size: 0.44, to: n)
                return [m]
            }
        }

        // D-pad and face buttons, each in a shallow well.
        for x in [CGFloat(-5), 5] { disc(1.95, 0.06, x, 0.6, face, skin(dark, rough: 0.8)) }
        for k in ["up", "down", "left", "right"] {
            part(k, at[k]!.x, at[k]!.y, face + 0.18, sink: 0.17, glow: accent) { n in
                let m = skin(key)
                let g = slab(PadShape.arm(k), 0.44, chamfer: 0.1)
                add(g, 0, 0, 0, to: n, m)
                return [m]
            }
        }
        for (k, c) in PadShape.faceColors {
            part(k, at[k]!.x, at[k]!.y, face + 0.18, sink: 0.22, glow: c) { n in
                let cap = skin(NSColor(white: 0.07, alpha: 1), rough: 0.22), sign = skin(c, rough: 0.5)
                let g = SCNCylinder(radius: 0.56, height: 0.5)
                g.radialSegmentCount = 64
                add(g, 0, 0, 0, to: n, cap).eulerAngles.x = .pi / 2
                add(slab(PadShape.sign(k, size: 0.33, line: 0.085), 0.03, chamfer: 0), 0, 0, 0.26, to: n, sign)
                return [cap, sign]
            }
        }

        // Sticks: a dark socket, and a stalk with a dished cap that leans about its foot.
        for (side, k) in [("L", "leftStick"), ("R", "rightStick")] {
            let p = at[k]!
            disc(1.32, 0.08, p.x, p.y, face, skin(dark, rough: 0.9))
            add(SCNTorus(ringRadius: 1.28, pipeRadius: 0.11), p.x, p.y, face + 0.03, skin(NSColor(white: 0.17, alpha: 1), rough: 0.3)).eulerAngles.x = .pi / 2
            part("\(side)3", p.x, p.y, face - 0.3, sink: 0.24, glow: accent) { n in
                let m = skin(NSColor(white: 0.10, alpha: 1), rough: 0.65), rim = skin(NSColor(white: 0.16, alpha: 1), rough: 0.55)
                disc(0.42, 1.2, 0, 0, 0.6, to: n, skin(dark))
                disc(0.94, 0.26, 0, 0, 1.22, to: n, m)
                let edge = SCNTorus(ringRadius: 0.84, pipeRadius: 0.15)
                edge.ringSegmentCount = 72
                add(edge, 0, 0, 1.33, to: n, rim).eulerAngles.x = .pi / 2
                text("\(side)3", 0, 0, 1.36, size: 0.42, white: 0.5, to: n)
                return [m, rim]
            }
        }

        part("touchpad", at["touchpad"]!.x, at["touchpad"]!.y, face + 0.02, sink: 0.07, glow: accent) { n in
            let m = skin(NSColor(white: 0.17, alpha: 1), rough: 0.36)
            add(slab(NSBezierPath(roundedRect: NSRect(x: -2.1, y: -0.95, width: 4.2, height: 1.9), xRadius: 0.24, yRadius: 0.24), 0.22, chamfer: 0.06), 0, 0, 0, to: n, m)
            return [m]
        }
        for k in ["share", "options"] {
            part(k, at[k]!.x, at[k]!.y, face + 0.05, sink: 0.12, glow: accent) { n in
                let m = skin(NSColor(white: 0.24, alpha: 1))
                add(SCNCapsule(capRadius: 0.16, height: 0.86), 0, 0, 0, to: n, m)
                return [m]
            }
            text(KeyMaps.name(k), at[k]!.x + (k == "share" ? 0 : 0.05), 1.08, face + 0.01, size: 0.27, white: 0.5)
        }
        part("ps", at["ps"]!.x, at["ps"]!.y, face + 0.05, sink: 0.12, glow: PadShape.lightBar) { n in
            let m = skin(NSColor(white: 0.2, alpha: 1), rough: 0.3)
            disc(0.46, 0.24, 0, 0, 0, to: n, m)
            text("PS", 0, 0, 0.13, size: 0.36, white: 0.9, to: n)
            return [m]
        }

        // The light bar sits on the slope between the face and the top edge.
        bar = skin(NSColor(white: 0.05, alpha: 1), rough: 0.2)
        bar.emission.contents = PadShape.lightBar
        add(SCNBox(width: 3.6, height: 0.34, length: 0.16, chamferRadius: 0.08), 0, 2.72, face - 0.14, bar).eulerAngles.x = -0.62
        (barLight.type, barLight.color, barLight.intensity) = (.omni, PadShape.lightBar, 0)
        (barLight.attenuationStartDistance, barLight.attenuationEndDistance) = (0.5, 6)
        let glow = SCNNode()
        glow.light = barLight
        glow.position = SCNVector3(0, 3.6, face + 1)
        body.addChildNode(glow)

        // A soft shadow on whatever is behind the pad.
        let ground = SCNPlane(width: 23, height: 15)
        let m = SCNMaterial()
        (m.lightingModel, m.writesToDepthBuffer, m.isDoubleSided) = (.constant, false, false)
        m.diffuse.contents = ControllerView.shadow()
        add(ground, 0, -2.4, -2.2, to: scene.rootNode, m).renderingOrder = -1

        // A key light from the upper left and a cool rim. Neither throws a shadow: a shadow
        // map cost 25 MB and a tenth of the drawing time, and the wells are dark without one.
        let warm = NSColor(srgbRed: 1, green: 0.98, blue: 0.95, alpha: 1), cool = NSColor(srgbRed: 0.72, green: 0.84, blue: 1, alpha: 1)
        for (at, power, tint) in [(SCNVector3(-7, 9, 14), CGFloat(1100), warm), (SCNVector3(10, 8, -4), 800, cool)] {
            let n = SCNNode(), l = SCNLight()
            (l.type, l.intensity) = (.directional, power)
            l.color = tint
            (n.light, n.position) = (l, at)
            n.look(at: SCNVector3(0, 0, 0))
            scene.rootNode.addChildNode(n)
        }

        let camera = SCNCamera()
        (camera.fieldOfView, camera.zNear, camera.zFar) = (32, 1, 200)
        cameraNode.camera = camera
        aim()
        scene.rootNode.addChildNode(cameraNode)
        return scene
    }

    /// The room the pad reflects: a dark floor, a pale ceiling and two long lamps.
    private static func room() -> NSImage {
        NSImage(size: NSSize(width: 256, height: 128), flipped: false) { r in
            NSGradient(colors: [NSColor(srgbRed: 0.05, green: 0.05, blue: 0.06, alpha: 1), NSColor(srgbRed: 0.15, green: 0.16, blue: 0.18, alpha: 1), NSColor(srgbRed: 0.40, green: 0.43, blue: 0.48, alpha: 1)])?.draw(in: r, angle: 90)
            NSColor.white.setFill()
            NSBezierPath(roundedRect: NSRect(x: 20, y: 84, width: 70, height: 16), xRadius: 8, yRadius: 8).fill()
            NSBezierPath(roundedRect: NSRect(x: 160, y: 92, width: 60, height: 10), xRadius: 5, yRadius: 5).fill()
            return true
        }
    }

    private static func shadow() -> NSImage {
        NSImage(size: NSSize(width: 256, height: 256), flipped: false) { r in
            let steps: [CGFloat] = [0.40, 0.30, 0.12, 0.03, 0]
            NSGradient(colors: steps.map { NSColor(srgbRed: 0, green: 0, blue: 0, alpha: $0) })?
                .draw(fromCenter: CGPoint(x: r.midX, y: r.midY), radius: 0, toCenter: CGPoint(x: r.midX, y: r.midY), radius: r.width / 2, options: [])
            return true
        }
    }

    // MARK: readings

    /// Pushes the latest readings into the model. Does nothing when nothing changed.
    func apply() {
        let r = readings
        var p = Pose(on: r.connected, lit: r.connected ? r.pressed : [], hinted: hinted, hovered: hovered)
        if let held { p.lit.insert(held) }
        if r.connected {
            // A hundredth is less than a pixel; finer than that the sticks never hold still.
            func fine(_ v: CGFloat) -> CGFloat { (v * 100).rounded() / 100 }
            p.sticks = [r.leftStick, r.rightStick].map { CGPoint(x: fine($0.x), y: fine($0.y)) }
            p.triggers = [r.leftTrigger, r.rightTrigger].map { ($0 * 100).rounded() / 100 }
        }
        if held == "L2" { p.triggers[0] = 1 }
        if held == "R2" { p.triggers[1] = 1 }
        guard p != shown else { return }
        let before = shown
        shown = p

        SCNTransaction.begin()
        // A stick or a trigger is followed as it is read, one picture a reading. Gliding
        // between readings would double what is drawn while a pad is in use.
        let glides = before?.hovered != p.hovered || before?.lit != p.lit || before?.hinted != p.hinted
        SCNTransaction.animationDuration = Motion.still ? 0 : before?.on != p.on ? 0.26 : glides ? 0.1 : 0
        shell.diffuse.contents = NSColor(white: p.on ? 0.12 : 0.055, alpha: 1)
        bar.emission.intensity = p.on ? 1.6 : 0
        barLight.intensity = p.on ? 420 : 0
        for (k, part) in parts {
            let lean = k == "L3" ? p.sticks[0] : k == "R3" ? p.sticks[1] : .zero
            let pull = k == "L2" ? p.triggers[0] : k == "R2" ? p.triggers[1] : 0
            let on = p.lit.contains(k) || pull > 0.5, over = p.hovered == k || p.hinted.contains(k)
            let far = min(hypot(lean.x, lean.y), 1)
            // With no pad, the button that turns one on is the one thing lit.
            let light: CGFloat = on ? 0.95 : over ? 0.42 : far > 0.12 ? far * 0.3 : k == "ps" && !p.on ? 0.6 : 0
            for m in part.skins where m.emission.intensity != light { m.emission.intensity = light }
            var at = part.home
            at.z += on ? -part.sink : p.hovered == k && part.sink > 0 ? 0.1 : 0
            part.node.position = at
            if part.sink == 0 { part.node.eulerAngles.x = -CGFloat(pull) * 0.42 }
            if k.hasSuffix("3") { part.node.eulerAngles = SCNVector3(-lean.y * 0.38, lean.x * 0.38, 0) }
        }
        for (i, k) in ["L2", "R2"].enumerated() { fills[k]?.scale.x = max(0.001, CGFloat(p.triggers[i])) }
        SCNTransaction.commit()

        if before?.on != p.on, !Motion.still { p.on ? wake() : beckon() }
    }

    /// Stops any hop half way, so nothing is left running behind a closed window.
    func rest() {
        for part in parts.values { part.node.removeAllActions(); part.node.scale = SCNVector3(1, 1, 1) }
        point(at: nil)
    }

    /// A pad has arrived: its parts give one small hop, left to right.
    private func wake() {
        for part in parts.values {
            let wait = Double(part.home.x + 7) * 0.025
            part.node.runAction(.sequence([.wait(duration: wait), .scale(to: 1.16, duration: 0.09), .scale(to: 1, duration: 0.16)]), forKey: "hop")
        }
    }

    /// No pad: PS, the button that turns one on, swells three times and then stays lit.
    private func beckon() {
        let swell = SCNAction.sequence([.scale(to: 1.35, duration: 0.35), .scale(to: 1, duration: 0.45)])
        swell.timingMode = .easeInEaseOut
        parts["ps"]?.node.runAction(.repeat(swell, count: 3), forKey: "hop")
    }
}

/// The name of the part under the pointer, on a small dark plate.
final class PadLabel: NSView {
    private let text = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        text.font = .systemFont(ofSize: 14, weight: .semibold)
        text.translatesAutoresizingMaskIntoConstraints = false
        addSubview(text)
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12), text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            text.topAnchor.constraint(equalTo: topAnchor, constant: 5), text.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
        ])
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ s: String, tint: NSColor?) {
        text.stringValue = s
        text.textColor = tint ?? .white
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.08, alpha: 0.88).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
