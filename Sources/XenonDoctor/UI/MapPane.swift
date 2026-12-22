import AppKit

/// The Controller map tab: one sub-tab per game, the pad drawn flat with every control
/// labelled in two tidy columns, a line from each label to its control, and a press on
/// the pad lighting both the control and its label. Pointing does the same from either
/// end, and pointing at a chord lights everything it is made of. The labels come from
/// KeyMaps; the presses come from the pad's own reports, the same source as the tester.
final class MapPane: NSView {
    private let picker = NSSegmentedControl(labels: Game.all.map { $0.title }, trackingMode: .selectOne, target: nil, action: nil)
    let map = PadMapView()
    private(set) var cells: [ChordCell] = []
    private let chords = NSGridView()
    /// The grid's edge pins, switched off while it is hidden: an empty grid otherwise
    /// demands zero width and the window follows it.
    private var chordEdges: [NSLayoutConstraint] = []
    private var mapShare: NSLayoutConstraint!
    private var mapWhole: NSLayoutConstraint!
    private var timer: Timer?

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 640, height: 580))
        autoresizingMask = [.width, .height]
        // A control lights the chords that use it, and a chord lights its controls.
        map.onHover = { [weak self] key in self?.cells.forEach { $0.lit = key.map($0.keys.contains) ?? false } }
        picker.selectedSegment = 0
        picker.target = self
        picker.action = #selector(pick)
        picker.segmentDistribution = .fillEqually
        chords.rowSpacing = 5
        chords.columnSpacing = 10
        chords.xPlacement = .fill
        map.setContentHuggingPriority(.init(1), for: .vertical)
        map.setContentCompressionResistancePriority(.init(1), for: .vertical)

        let column = NSStackView(views: [picker, map, chords])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 10
        column.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 14, right: 20)
        column.translatesAutoresizingMaskIntoConstraints = false
        // The column lives in a scroll view, so a long chord table scrolls under a short
        // window instead of resizing it or falling off the bottom.
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(column)
        let scroll = NSScrollView(frame: bounds)
        scroll.autoresizingMask = [.width, .height]
        scroll.documentView = doc
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        addSubview(scroll)
        // The window's own size sits at priority 500. Everything here that wants room
        // asks below that, so the tab fits the window instead of resizing it.
        let mapMin = map.heightAnchor.constraint(greaterThanOrEqualToConstant: 300)
        mapMin.priority = NSLayoutConstraint.Priority(499)
        // With a chord table the pad takes the upper part; without one it takes the tab.
        mapShare = map.heightAnchor.constraint(equalTo: scroll.contentView.heightAnchor, multiplier: 0.62)
        mapShare.priority = NSLayoutConstraint.Priority(400)
        mapWhole = map.heightAnchor.constraint(equalTo: scroll.contentView.heightAnchor, constant: -80)
        mapWhole.priority = NSLayoutConstraint.Priority(400)
        let mapFill = mapShare!
        chords.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(498), for: .vertical)
        chords.setContentHuggingPriority(NSLayoutConstraint.Priority(498), for: .vertical)
        chordEdges = [
            chords.leadingAnchor.constraint(equalTo: column.leadingAnchor, constant: 20),
            chords.trailingAnchor.constraint(equalTo: column.trailingAnchor, constant: -20),
        ]
        NSLayoutConstraint.activate([
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            column.topAnchor.constraint(equalTo: doc.topAnchor),
            column.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            column.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
            mapFill,
            picker.leadingAnchor.constraint(equalTo: column.leadingAnchor, constant: 20),
            picker.trailingAnchor.constraint(equalTo: column.trailingAnchor, constant: -20),
            map.leadingAnchor.constraint(equalTo: column.leadingAnchor, constant: 20),
            map.trailingAnchor.constraint(equalTo: column.trailingAnchor, constant: -20),
            mapMin,
        ] + chordEdges)
        pick()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    var game: Game { Game.all[max(0, picker.selectedSegment)] }

    @objc private func pick() {
        map.actions = KeyMaps.actions(for: game)
        map.point(at: [])
        rebuildChords(KeyMaps.chords(for: game))
        map.needsDisplay = true
    }

    /// The chord table: three across, each cell the chord in a muted weight and what it
    /// does in the text colour, so the eye lands on the action.
    private func rebuildChords(_ list: [(String, String)]) {
        while chords.numberOfRows > 0 {
            let row = chords.row(at: 0)
            for i in 0..<row.numberOfCells { row.cell(at: i).contentView?.removeFromSuperview() }
            chords.removeRow(at: 0)
        }
        cells = []
        chords.isHidden = list.isEmpty
        for c in chordEdges { c.isActive = !list.isEmpty }
        mapShare?.isActive = !list.isEmpty
        mapWhole?.isActive = list.isEmpty
        let perRow = 3
        var i = 0
        while i < list.count {
            var row: [NSView] = []
            for j in i..<min(i + perRow, list.count) {
                let (chord, action) = list[j]
                let key = NSTextField(labelWithString: chord)
                key.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
                key.textColor = .secondaryLabelColor
                let what = NSTextField(labelWithString: action)
                what.font = NSFont.systemFont(ofSize: 10)
                what.textColor = .labelColor
                for f in [key, what] {
                    f.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(498), for: .vertical)
                    f.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(498), for: .horizontal)
                    f.lineBreakMode = .byTruncatingTail
                }
                let cell = ChordCell(views: [key, what], keys: KeyMaps.controls(inChord: chord))
                cell.onHover = { [weak self] in self?.map.point(at: $0) }
                cells.append(cell)
                row.append(cell)
            }
            while row.count < perRow { row.append(NSView()) }
            chords.addRow(with: row)
            // Three equal columns, so the table fills the width it has.
            if i == 0 { for v in row.dropFirst() { v.widthAnchor.constraint(equalTo: row[0].widthAnchor).isActive = true } }
            i += perRow
        }
    }

    func select(_ game: Game) {
        if let i = Game.all.firstIndex(where: { $0.link == game.link }) { picker.selectedSegment = i; pick() }
    }

    func start() {
        PadProbe.prepare()
        tick(first: true)
        pace(1.0 / 30)
    }

    private func pace(_ interval: TimeInterval) {
        if let t = timer, t.isValid, t.timeInterval == interval { return }
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Thirty times a second while a pad sends, twice a second while none does.
    private func tick(first: Bool = false) {
        guard first || window?.isVisible == true && !isHidden && superview != nil else { timer?.invalidate(); timer = nil; return }
        var pressed = Set<String>()
        let state = PadBattery.shared.latestState()
        if let s = state {
            pressed = s.buttons
            if hypot(s.leftX, s.leftY) > 0.5 { pressed.insert("leftStick") }
            if hypot(s.rightX, s.rightY) > 0.5 { pressed.insert("rightStick") }
            if s.leftTrigger > 0.5 { pressed.insert("L2") }
            if s.rightTrigger > 0.5 { pressed.insert("R2") }
        }
        map.connected = state != nil || PadBattery.shared.anyAttached
        map.pressed = pressed
        if !first { pace(state != nil && window?.occlusionState.contains(.visible) == true ? 1.0 / 30 : 0.5) }
    }
}

/// One chord of the table: its keys over what it does.
final class ChordCell: NSStackView {
    let keys: Set<String>
    var onHover: (Set<String>) -> Void = { _ in }
    var lit = false { didSet { if lit != oldValue { paint() } } }
    private var over = false

    init(views: [NSView], keys: Set<String>) {
        self.keys = keys
        super.init(frame: .zero)
        views.forEach(addArrangedSubview)
        (orientation, alignment, spacing) = (.vertical, .leading, 0)
        edgeInsets = NSEdgeInsets(top: 3, left: 7, bottom: 3, right: 7)
        wantsLayer = true
        layer?.cornerRadius = 6
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func mouseEntered(with event: NSEvent) { over = true; paint(); onHover(keys) }
    override func mouseExited(with event: NSEvent) { over = false; paint(); onHover([]) }

    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setAnimationDuration(Motion.still ? 0 : 0.13)
            layer?.backgroundColor = over || lit ? NSColor.controlAccentColor.withAlphaComponent(over ? 0.22 : 0.15).cgColor : nil
            CATransaction.commit()
        }
    }
}

/// The flat pad, its labels, and the lines between them.
final class PadMapView: NSView {
    var actions: [String: String] = [:] { didSet { needsDisplay = true } }
    var pressed = Set<String>() { didSet { if pressed != oldValue { glide() } } }
    var connected = false { didSet { if connected != oldValue { needsDisplay = true } } }
    /// The control under the pointer, on the pad or in a column.
    var onHover: ((String?) -> Void)?
    private(set) var pointed = Set<String>()

    override var isFlipped: Bool { false }

    // MARK: pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { hover(control(at: convert(event.locationInWindow, from: nil))) }
    override func mouseExited(with event: NSEvent) { hover(nil) }

    /// Where a control is drawn, in the view.
    func place(of key: String) -> CGPoint { geometry().point(PadShape.anchors[key] ?? .zero) }

    private func hover(_ key: String?) {
        let next = key.map { Set([$0]) } ?? []
        guard next != pointed else { return }
        point(at: next)
        onHover?(key)
    }

    func point(at keys: Set<String>) {
        guard keys != pointed else { return }
        pointed = keys
        glide()
    }

    /// The control at a point: its label's row in a column, or the nearest one on the pad.
    func control(at p: CGPoint) -> String? {
        let l = geometry()
        if let row = [true, false].flatMap({ labels(l, left: $0) }).first(where: { $0.box.insetBy(dx: -4, dy: -1).contains(p) }) { return row.key }
        let near = PadShape.anchors.map { key, a -> (String, CGFloat) in
            let q = l.point(a), reach: CGFloat = key == "touchpad" ? 2.0 : key == "L3" || key == "R3" ? 0.35 : key.hasSuffix("Stick") ? 1.05 : 0.62
            return (key, hypot(q.x - p.x, q.y - p.y) / (reach * l.scale))
        }.min { $0.1 < $1.1 }
        return near.flatMap { $0.1 <= 1 ? $0.0 : nil }
    }

    // MARK: glow

    /// How lit each control is, 0 to 1, on its way to where it should be.
    private var glow: [String: CGFloat] = [:]
    private var stepper: Timer?

    private func target(_ key: String) -> CGFloat { pressed.contains(key) ? 1 : pointed.contains(key) ? 0.7 : 0 }

    /// Moves the light over an eighth of a second and stops. No timer runs at rest.
    private func glide() {
        if Motion.still || window?.isVisible != true { settle(); return }
        guard stepper == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            var moving = false
            for key in KeyMaps.controls {
                let now = self.glow[key] ?? 0, to = self.target(key)
                guard now != to else { continue }
                let next = now + max(-0.14, min(0.14, to - now))
                self.glow[key] = next
                moving = moving || next != to
            }
            self.needsDisplay = true
            if !moving { t.invalidate(); self.stepper = nil }
        }
        RunLoop.main.add(t, forMode: .common)
        stepper = t
    }

    func settle() {
        stepper?.invalidate()
        stepper = nil
        for key in KeyMaps.controls { glow[key] = target(key) }
        needsDisplay = true
    }

    // MARK: layout

    private struct Layout {
        let scale: CGFloat
        let origin: CGPoint   // view point of scene (0, 0)
        let columnWidth: CGFloat
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: origin.x + p.x * scale, y: origin.y + p.y * scale) }
    }

    private func geometry() -> Layout {
        let columnWidth = min(170, max(140, bounds.width * 0.24))
        let padWidth = bounds.width - 2 * columnWidth - 16
        let scale = max(min(padWidth / 17.6, (bounds.height - 24) / 11), 1)
        // The pad spans y from -6.2 to 4.6 in scene units; centre that span vertically.
        let origin = CGPoint(x: bounds.midX, y: bounds.midY + 0.8 * scale)
        return Layout(scale: scale, origin: origin, columnWidth: columnWidth)
    }

    private struct Label { let key: String, y: CGFloat, name: NSAttributedString, detail: NSAttributedString, box: NSRect }

    /// One column's labels, top to bottom by where the control sits on the pad.
    private func labels(_ l: Layout, left: Bool) -> [Label] {
        let keys = KeyMaps.controls.filter { KeyMaps.isLeft($0) == left }
            .sorted { (PadShape.anchors[$0]?.y ?? 0) > (PadShape.anchors[$1]?.y ?? 0) }
        let top = bounds.maxY - 10, step = (bounds.height - 20) / CGFloat(max(keys.count, 1))
        let x0 = left ? bounds.minX + 6 : bounds.maxX - l.columnWidth - 6
        let busy = !pointed.isEmpty
        return keys.enumerated().map { i, key in
            let y = top - step * (CGFloat(i) + 0.5), action = actions[key], on = target(key) > 0
            let faded: CGFloat = busy && !on ? 0.4 : 1
            func text(_ s: String, _ font: NSFont, _ c: NSColor) -> NSAttributedString {
                NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: faded < 1 ? c.withAlphaComponent(faded * c.alphaComponent) : c])
            }
            let name = text(KeyMaps.name(key), .systemFont(ofSize: 11, weight: .semibold), action == nil && !on ? .tertiaryLabelColor : .labelColor)
            let detail = text(action ?? "nothing", .systemFont(ofSize: 10), action == nil ? .tertiaryLabelColor : on ? .labelColor : .secondaryLabelColor)
            let w = max(name.size().width, detail.size().width), h = name.size().height + detail.size().height
            let box = NSRect(x: (left ? x0 : x0 + l.columnWidth - w) - 6, y: y - detail.size().height - 1, width: w + 12, height: h + 3)
            return Label(key: key, y: y, name: name, detail: detail, box: box)
        }
    }

    // MARK: drawing

    override func draw(_ dirtyRect: NSRect) {
        let l = geometry()
        let all = [true, false].map { labels(l, left: $0) }
        drawPad(l)
        for (i, column) in all.enumerated() {
            // The lit lines go on top of the quiet ones.
            for row in column.sorted(by: { (glow[$0.key] ?? 0) < (glow[$1.key] ?? 0) }) { drawLabel(l, row, left: i == 0) }
        }
    }

    private func light(_ key: String) -> NSColor { PadShape.faceColors[key] ?? .controlAccentColor }

    private func drawPad(_ l: Layout) {
        let s = l.scale
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
            let p = l.point(CGPoint(x: x, y: y))
            return NSRect(x: p.x - w * s / 2, y: p.y - h * s / 2, width: w * s, height: h * s)
        }
        func box(_ key: String, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
            let a = PadShape.anchors[key]!
            return NSBezierPath(roundedRect: rect(a.x, a.y, w, h), xRadius: r * s, yRadius: r * s)
        }
        func placed(_ p: NSBezierPath, _ a: CGPoint) -> NSBezierPath {
            let q = l.point(a)
            p.transform(using: AffineTransform(scale: s))
            p.transform(using: AffineTransform(translationByX: q.x, byY: q.y))
            return p
        }
        func shade(_ p: NSBezierPath, _ top: CGFloat, _ low: CGFloat) {
            NSGradient(starting: NSColor(white: low, alpha: 1), ending: NSColor(white: top, alpha: 1))?.draw(in: p, angle: 90)
        }
        /// A control: its own shading, then its light over it, with a glow around it.
        func control(_ p: NSBezierPath, _ key: String, _ top: CGFloat = 0.40, _ low: CGFloat = 0.25) {
            let on = glow[key] ?? 0
            shade(p, top, low)
            if on > 0 {
                NSGraphicsContext.saveGraphicsState()
                let halo = NSShadow()
                halo.shadowColor = light(key).withAlphaComponent(on)
                halo.shadowBlurRadius = 0.9 * s
                halo.set()
                light(key).withAlphaComponent(on * 0.92).setFill()
                p.fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            NSColor(white: 1, alpha: 0.10 + 0.3 * on).setStroke()
            p.lineWidth = 0.8
            p.stroke()
        }

        // Shoulders stand behind the body's top edge.
        for side in ["L", "R"] {
            control(box("\(side)2", 2.9, 1.3, 0.45), "\(side)2")
            control(box("\(side)1", 3.2, 0.7, 0.28), "\(side)1")
        }
        let body = placed(PadShape.body(), .zero)
        NSGraphicsContext.saveGraphicsState()
        let drop = NSShadow()
        drop.shadowColor = NSColor.black.withAlphaComponent(0.35)
        (drop.shadowBlurRadius, drop.shadowOffset) = (0.9 * s, NSSize(width: 0, height: -0.3 * s))
        drop.set()
        NSColor(white: 0.18, alpha: 1).setFill()
        body.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(colors: [NSColor(white: 0.13, alpha: 1), NSColor(white: 0.20, alpha: 1), NSColor(white: 0.29, alpha: 1)])?.draw(in: body, angle: 90)
        NSColor(white: 1, alpha: 0.14).setStroke()
        body.lineWidth = 1
        body.stroke()

        // The light bar is on while a pad is connected.
        let bar = NSBezierPath(roundedRect: rect(0, 2.62, 3.6, 0.26), xRadius: 0.13 * s, yRadius: 0.13 * s)
        NSGraphicsContext.saveGraphicsState()
        if connected {
            let halo = NSShadow()
            (halo.shadowColor, halo.shadowBlurRadius) = (PadShape.lightBar, 0.9 * s)
            halo.set()
        }
        (connected ? PadShape.lightBar : NSColor(white: 0.08, alpha: 1)).setFill()
        bar.fill()
        NSGraphicsContext.restoreGraphicsState()

        let well = NSColor(white: 0.09, alpha: 1)
        for x in [CGFloat(-5), 5] { well.setFill(); NSBezierPath(ovalIn: rect(x, 0.6, 3.9, 3.9)).fill() }
        for k in ["up", "down", "left", "right"] { control(placed(PadShape.arm(k), PadShape.anchors[k]!), k) }
        for (k, c) in PadShape.faceColors {
            let a = PadShape.anchors[k]!
            control(NSBezierPath(ovalIn: rect(a.x, a.y, 1.14, 1.14)), k, 0.24, 0.12)
            ((glow[k] ?? 0) > 0.5 ? NSColor(white: 0.08, alpha: 1) : c).setFill()
            placed(PadShape.sign(k, size: 0.33, line: 0.1), a).fill()
        }
        // Sticks: the ring lights for the click, the cap for the stick.
        for (side, k) in [("L", "leftStick"), ("R", "rightStick")] {
            let a = PadShape.anchors[k]!
            well.setFill(); NSBezierPath(ovalIn: rect(a.x, a.y, 2.7, 2.7)).fill()
            control(NSBezierPath(ovalIn: rect(a.x, a.y, 2.3, 2.3)), "\(side)3", 0.30, 0.17)
            control(NSBezierPath(ovalIn: rect(a.x, a.y, 1.6, 1.6)), k, 0.18, 0.27)
        }
        control(box("touchpad", 4.2, 1.9, 0.24), "touchpad", 0.33, 0.27)
        for k in ["share", "options"] { control(box(k, 0.34, 0.86, 0.17), k, 0.5, 0.4) }
        control(NSBezierPath(ovalIn: rect(0, -1.1, 0.94, 0.94)), "ps", 0.42, 0.28)
    }

    private func drawLabel(_ l: Layout, _ row: Label, left: Bool) {
        let on = glow[row.key] ?? 0, tint = light(row.key)
        if on > 0 {
            let plate = NSBezierPath(roundedRect: row.box, xRadius: 6, yRadius: 6)
            tint.withAlphaComponent(0.22 * on).setFill()
            plate.fill()
            tint.withAlphaComponent(0.6 * on).setStroke()
            plate.lineWidth = 1
            plate.stroke()
        }
        let x = row.box.minX + 6
        func across(_ s: NSAttributedString) -> CGFloat { left ? x : row.box.maxX - 6 - s.size().width }
        row.name.draw(at: CGPoint(x: across(row.name), y: row.y))
        row.detail.draw(at: CGPoint(x: across(row.detail), y: row.y - row.detail.size().height + 1))

        // The line leaves the label level and bends to its control, so the lines fan out.
        guard let a = PadShape.anchors[row.key] else { return }
        let end = l.point(a), from = CGPoint(x: left ? row.box.maxX + 3 : row.box.minX - 3, y: row.y)
        let edge = left ? max(from.x, bounds.minX + l.columnWidth - 8) : min(from.x, bounds.maxX - l.columnWidth + 8)
        let line = NSBezierPath()
        line.move(to: from)
        line.line(to: CGPoint(x: edge, y: from.y))
        let pull = (end.x - edge) * 0.45
        line.curve(to: end, controlPoint1: CGPoint(x: edge + pull, y: from.y), controlPoint2: CGPoint(x: end.x - pull, y: end.y))
        line.lineWidth = 0.8 + 1.2 * on
        let quiet: CGFloat = pointed.isEmpty ? 0.32 : 0.12
        (on > 0 ? tint.withAlphaComponent(max(on, quiet)) : NSColor.secondaryLabelColor.withAlphaComponent(quiet)).setStroke()
        line.stroke()
        // A face button wears its own sign; a dot would cover it.
        guard PadShape.faceColors[row.key] == nil else { return }
        let r = 1.8 + 1.2 * on
        (on > 0 ? NSColor.white : NSColor(white: 0.75, alpha: pointed.isEmpty ? 0.8 : 0.3)).setFill()
        NSBezierPath(ovalIn: NSRect(x: end.x - r, y: end.y - r, width: r * 2, height: r * 2)).fill()
    }
}
