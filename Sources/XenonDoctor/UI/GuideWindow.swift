import AppKit
import Combine
import SwiftUI

/// The Stratos Xenon guide as formatted text: what to do when a pad misbehaves first, then
/// the everyday, then reference. Short bullets, button names in bold, and three kinds of
/// callout (do this, careful, why). Every line was confirmed on the owner's pads or comes
/// from the Cosmic Byte manual; nothing invented. Shown in the Guide tab of the window.
enum GuideWindow {
    fileprivate enum Block {
        case p(String)
        case bullet(String)
        case doThis(String)
        case careful(String)
        case why(String)
        case link(String, String)
    }

    /// One heading and what is under it. The ones with a symbol are the troubles, each with
    /// a button at the top that goes to it.
    fileprivate struct Part {
        let title: String
        var symbol: String?
        let blocks: [Block]
    }

    /// `**text**` marks a button name or key phrase, rendered bold in the accent color.
    /// The pad list comes from the registry, so an added pad shows up here too.
    fileprivate static var parts: [Part] {
        [
        Part(title: "Won't connect", symbol: "power", blocks: [
            .doThis("Press **PS** once. The light bar blinks, then goes solid within five seconds."),
            .doThis("Still off: charge the pad with its USB-C cable for half an hour, then hold **Share** and **PS** together. A flat pad blinks and never connects."),
            .bullet("A pad this Mac has never seen is paired first: see Pairing below."),
        ]),
        Part(title: "Connects, then drops", symbol: "bolt.slash.fill", blocks: [
            .doThis("Hold **Share** and **PS** together for about four seconds until the light bar blinks fast, then let go. It connects and stays."),
            .bullet("You do not need to forget the pad in Bluetooth settings."),
            .why("After a crash or a forced restart the Mac loses the pad's service record, and the pad only hands it out while in pairing mode."),
        ]),
        Part(title: "Wrong pad", symbol: "arrow.left.arrow.right", blocks: [
            .doThis("With two pads on, the game listens to the first. Hold **PS** for ten seconds on the one you are not using to turn it off."),
        ] + Pads.known.map { p in .bullet("**\(p.mark)** pencil mark: \(p.note.map { "\($0). " } ?? "")Bluetooth address \(p.mac).") } + [
            .bullet("The Mac shows a pad under the name it was given when first paired."),
            .bullet("Another pad of the same model is added, and one that is gone is removed, in **Settings**, General."),
        ]),
        Part(title: "Game ignores the pad", symbol: "gamecontroller.fill", blocks: [
            .doThis("Open the **Button tester** tab. If buttons light there, the pad reaches the Mac and the problem is in Steam or the game."),
            .bullet("Stardew Valley reads the pad directly. Launch it from Steam as usual."),
            .bullet("Factorio reads the pad directly too, once its input method is set to game controller. The button on the Factorio row sets it."),
            .bullet("Undertale cannot read a pad on a Mac. While Undertale is the front window, Xenon Doctor presses its keys for you. This needs the Accessibility switch on once; the Undertale row takes you there."),
        ]),
        Part(title: "Two rules that keep it working", blocks: [
            .careful("Never use Steam's **Stop** button on a game. Quit the game from its own menu. The one time this Mac froze, Stop had just been used with a pad connected."),
            .careful("Xenon Doctor keeps Steam Input off for the games. If the Steam row ever goes yellow, click **Fix Steam settings** and nothing else; Steam quits and comes back on its own within a minute."),
        ]),
        Part(title: "When you are done", blocks: [
            .doThis("Close the game, then hold **PS** for about ten seconds until the light bar goes dark."),
        ]),
        Part(title: "Undertale on the pad", blocks: [
            .bullet("**D-pad** or **left stick**: move. **Cross**: confirm (Z). **Circle**, **Square**, or hold **R2**: cancel, and skip text while held (X)."),
            .bullet("**Triangle** or click the **touchpad**: menu (C). **Options**: Enter. **Share**: fullscreen on and off (F4)."),
        ]),
        Part(title: "Factorio on the pad", blocks: [
            .bullet("Factorio's hints use Xbox letters. On this pad **A** is Cross, **B** is Circle, **X** is Square, **Y** is Triangle."),
            .bullet("Left stick moves, right stick aims the cursor, click it to free the cursor. **Cross** builds and opens things, **Square** mines and uses, **Circle** clears the cursor or picks a pipette, **Triangle** opens your character."),
            .bullet("**L1** opens the quick panel, **R1** shoots, **Options** is the menu, **Share** is the map. **R2** with a button is the alternate action (R2 + Cross places a ghost)."),
            .bullet("Xenon Doctor adds what Factorio keeps on Steam Deck paddles: **L2 + R2 + left** copy, **L2 + R2 + right** paste, **L2 + Options** search, **L2 + R2 + Options** blueprint library, **L2 + R2 + Triangle** undo, **L2 + R2 + Square** redo. And for the two buttons Factorio leaves empty: click the **touchpad** to zoom in, **L2** + touchpad to zoom out, click **L3** for technology."),
            .bullet("The full chord table is on the Controller map tab, Factorio."),
        ]),
        Part(title: "Pairing a pad to a new Mac", blocks: [
            .doThis("Open System Settings, Bluetooth. Hold **Share** and **PS** on the pad until the light bar blinks fast. Click **Connect** next to the pad when it appears."),
            .bullet("Pair the second pad the same way. Both can stay paired."),
        ]),
        Part(title: "Modes", blocks: [
            .bullet("The pad has several modes. On a Mac it must be in PS4 mode, which is what it uses when paired as above."),
            .bullet("**Share** and **Options** held together for two seconds switches X-input and D-input. If the pad ever acts strangely, turn it off and on, then re-pair with **Share** and **PS**."),
        ]),
        Part(title: "Docs", blocks: [
            .link("Repository", "https://github.com/alcatraz627/xenon-doctor"),
            .link("README", "https://github.com/alcatraz627/xenon-doctor#readme"),
            .link("How it works and command modes", "https://github.com/alcatraz627/xenon-doctor/blob/main/docs/how-it-works.md"),
            .link("Releases", "https://github.com/alcatraz627/xenon-doctor/releases"),
        ]),
        ]
    }

    private static let signs: [String: (String, NSColor)] = [
        "Cross": ("✕", .systemBlue), "Circle": ("○", .systemRed), "Square": ("□", .systemPink), "Triangle": ("△", .systemGreen),
    ]

    fileprivate static func attributed(_ part: Part) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let k = Prefs.shared.textSize.text()
        let body = NSFont.systemFont(ofSize: Prefs.shared.size(13))
        let bold = NSFont.systemFont(ofSize: Prefs.shared.size(13), weight: .semibold)

        func para(spacingBefore: CGFloat, spacingAfter: CGFloat, indent: CGFloat = 0, hang wide: CGFloat = 18) -> NSParagraphStyle {
            let hang = wide * k
            let p = NSMutableParagraphStyle()
            p.paragraphSpacingBefore = spacingBefore
            p.paragraphSpacing = spacingAfter
            p.firstLineHeadIndent = indent
            // The mark and the words are set apart by a tab, so every line starts level.
            p.headIndent = indent == 0 ? 0 : indent + hang
            p.tabStops = [NSTextTab(textAlignment: .left, location: indent + hang)]
            p.lineSpacing = 2
            return p
        }

        func inline(_ text: String, color: NSColor, font: NSFont = body) -> NSAttributedString {
            let s = NSMutableAttributedString()
            let parts = text.components(separatedBy: "**")
            for (i, part) in parts.enumerated() {
                let strong = i % 2 == 1
                // A face button is named with the sign it wears, in the sign's colour.
                let sign = strong ? GuideWindow.signs[part] : nil
                s.append(NSAttributedString(string: (sign.map { $0.0 + "\u{2009}" } ?? "") + part, attributes: [
                    .font: strong ? bold : font,
                    .foregroundColor: sign?.1 ?? (strong ? NSColor.controlAccentColor : color),
                ]))
            }
            return s
        }

        func line(_ prefix: String, _ prefixColor: NSColor, _ text: String, _ color: NSColor, style: NSParagraphStyle) {
            let s = NSMutableAttributedString(string: prefix, attributes: [.font: bold, .foregroundColor: prefixColor])
            s.append(inline(text, color: color))
            s.append(NSAttributedString(string: "\n"))
            s.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: s.length))
            out.append(s)
        }

        // The troubles have headings to find at a glance; the rest are quieter.
        out.append(NSAttributedString(string: (part.symbol == nil ? part.title.uppercased() : part.title) + "\n", attributes: [
            .font: NSFont.systemFont(ofSize: Prefs.shared.size(part.symbol == nil ? 11 : 15), weight: .bold),
            .foregroundColor: part.symbol == nil ? NSColor.secondaryLabelColor : .labelColor,
            .kern: part.symbol == nil ? 1.2 : 0,
            .paragraphStyle: para(spacingBefore: 0, spacingAfter: 6),
        ]))
        for b in part.blocks {
            switch b {
            case .p(let t):
                line("", .clear, t, .secondaryLabelColor, style: para(spacingBefore: 0, spacingAfter: 6))
            case .link(let text, let url):
                let s = NSMutableAttributedString(string: text + "\n", attributes: [
                    .font: body,
                    .foregroundColor: NSColor.linkColor,
                    .link: URL(string: url) as Any,
                    .paragraphStyle: para(spacingBefore: 0, spacingAfter: 6),
                ])
                out.append(s)
            case .bullet(let t):
                line("•\t", .secondaryLabelColor, t, .labelColor, style: para(spacingBefore: 0, spacingAfter: 4, indent: 8))
            case .doThis(let t):
                line("▶\t", .systemGreen, t, .labelColor, style: para(spacingBefore: 0, spacingAfter: 4, indent: 8))
            case .careful(let t):
                line("!\t", .systemOrange, t, .labelColor, style: para(spacingBefore: 0, spacingAfter: 4, indent: 8))
            case .why(let t):
                line("why\t", .secondaryLabelColor, t, .secondaryLabelColor, style: para(spacingBefore: 0, spacingAfter: 4, indent: 8, hang: 32))
            }
        }
        out.deleteCharacters(in: NSRange(location: out.length - 1, length: 1))   // the last line's own break
        return out
    }

    /// The guide as a scrolling page: the text, then the household's spinning mascot
    /// underneath it (an easter egg the owner asked for by name).
    static func scrollView() -> NSScrollView { GuideScroll() }
}

/// The guide's page. It is written again when the text size or the list of pads changes.
final class GuideScroll: NSScrollView {
    private let stack = NSStackView(), mascot = SpinningImageView(named: "beanu-boss", side: 240)
    private var troubles: [NSView] = []
    private var watches: [AnyCancellable] = []

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 620, height: 680))
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 20
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 22, bottom: 30, right: 22)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)
        documentView = doc
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: doc.topAnchor),
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
            doc.widthAnchor.constraint(equalTo: contentView.widthAnchor),
        ])
        hasVerticalScroller = true
        autohidesScrollers = true
        drawsBackground = false
        autoresizingMask = [.width, .height]
        write()
        watches = [
            Prefs.shared.$textSize.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.write() },
            NotificationCenter.default.publisher(for: Pads.changed).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.write() },
        ]
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private func write() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let parts = GuideWindow.parts, jumps = parts.filter { $0.symbol != nil }
        let name = NSTextField(labelWithString: "Stratos Xenon guide")
        name.font = .systemFont(ofSize: Prefs.shared.size(20), weight: .bold)
        add(name)
        stack.setCustomSpacing(12, after: name)
        add(NSHostingView(rootView: GuideJumps(titles: jumps.map { ($0.title, $0.symbol!) }) { [weak self] in self?.go(to: $0) }))
        troubles = []
        for part in parts {
            let text = NSTextField(labelWithAttributedString: GuideWindow.attributed(part))
            text.lineBreakMode = .byWordWrapping
            text.maximumNumberOfLines = 0
            text.isSelectable = true
            text.allowsEditingTextAttributes = true
            text.wantsLayer = true
            text.layer?.cornerRadius = 6
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            add(text)
            if part.symbol != nil { troubles.append(text) }
        }
        stack.addArrangedSubview(mascot)
    }

    private func add(_ v: NSView) {
        stack.addArrangedSubview(v)
        v.leadingAnchor.constraint(equalTo: stack.leadingAnchor, constant: 22).isActive = true
        v.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -22).isActive = true
    }

    /// Brings one trouble to the top and lights it for a moment.
    func go(to i: Int) {
        guard troubles.indices.contains(i), let doc = documentView else { return }
        doc.layoutSubtreeIfNeeded()
        let part = troubles[i], most = max(doc.frame.height - contentView.bounds.height, 0)
        let to = NSPoint(x: 0, y: min(max(part.convert(part.bounds, to: doc).minY - 14, 0), most))
        NSAnimationContext.runAnimationGroup { c in
            c.duration = Motion.still ? 0 : 0.2
            contentView.animator().setBoundsOrigin(to)
        }
        reflectScrolledClipView(contentView)
        let glow = CABasicAnimation(keyPath: "backgroundColor")
        effectiveAppearance.performAsCurrentDrawingAppearance { glow.fromValue = NSColor.controlAccentColor.withAlphaComponent(0.28).cgColor }
        (glow.toValue, glow.duration) = (NSColor.clear.cgColor, 1.4)
        part.layer?.add(glow, forKey: "glow")
    }
}

/// The four troubles as buttons, at the top of the guide.
struct GuideJumps: View {
    @ObservedObject var prefs = Prefs.shared
    let titles: [(String, String)]
    let go: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(titles.enumerated()), id: \.offset) { i, t in
                Button { go(i) } label: {
                    VStack(spacing: 6) {
                        Image(systemName: t.1).font(.system(size: prefs.size(16), weight: .semibold)).foregroundStyle(.orange).frame(height: prefs.size(18))
                        Text(t.0).font(.system(size: prefs.size(12), weight: .semibold)).multilineTextAlignment(.center).lineLimit(2)
                    }
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity).frame(height: prefs.size(68))
                }
                .buttonStyle(SoftButton(lit: true))
            }
        }
    }
}

/// An image that turns slowly, faster under the pointer and faster still when pressed.
/// macOS turns the layer, so the app draws nothing; it stands still while it is scrolled
/// out of sight, while its window is hidden, and with Reduce Motion on.
final class SpinningImageView: NSView {
    private let imageLayer = CALayer()
    private let side: CGFloat
    private var watches: [NSObjectProtocol] = []

    init(named name: String, side: CGFloat) {
        self.side = side
        super.init(frame: NSRect(x: 0, y: 0, width: side, height: side))
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: side).isActive = true
        heightAnchor.constraint(equalToConstant: side).isActive = true
        let url = Bundle.main.resourceURL?.appendingPathComponent("\(name).png")
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/\(name).png")
        let fallback = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/\(name).png")
        imageLayer.contents = NSImage(contentsOf: url) ?? NSImage(contentsOf: fallback)
        imageLayer.contentsGravity = .resizeAspect
        imageLayer.cornerRadius = 18
        imageLayer.masksToBounds = true
        layer?.addSublayer(imageLayer)
        SpinningImageView.last = self
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    deinit { watches.forEach(NotificationCenter.default.removeObserver) }

    override func layout() {
        super.layout()
        imageLayer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        imageLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        settle()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        watches.forEach(NotificationCenter.default.removeObserver)
        watches = []
        guard let window else { return }
        let clip = enclosingScrollView?.contentView
        clip?.postsBoundsChangedNotifications = true
        for (name, object) in [(NSWindow.didChangeOcclusionStateNotification, window), (NSView.boundsDidChangeNotification, clip)] as [(Notification.Name, AnyObject?)] {
            guard let object else { continue }
            watches.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in self?.settle() })
        }
    }

    /// Turning only while someone can see it.
    private(set) static weak var last: SpinningImageView?
    var turning: Bool { imageLayer.animation(forKey: "spin") != nil }

    private func settle() {
        let seen = window?.occlusionState.contains(.visible) == true && !visibleRect.isEmpty && !Motion.still
        guard seen != turning else { return }
        guard seen else { imageLayer.removeAnimation(forKey: "spin"); return }
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        (spin.fromValue, spin.toValue, spin.duration, spin.repeatCount) = (0, -2 * Double.pi, 14, .infinity)
        imageLayer.add(spin, forKey: "spin")
    }

    /// Changes pace without a jump: the turn goes on from where it is.
    private func pace(_ speed: Float) {
        let now = imageLayer.convertTime(CACurrentMediaTime(), from: nil)
        imageLayer.speed = speed
        imageLayer.timeOffset = now
        imageLayer.beginTime = superlayerNow()
    }
    private func superlayerNow() -> CFTimeInterval { layer?.convertTime(CACurrentMediaTime(), from: nil) ?? CACurrentMediaTime() }

    override func mouseEntered(with event: NSEvent) { pace(4) }
    override func mouseExited(with event: NSEvent) { pace(1) }
    override func mouseDown(with event: NSEvent) { pace(14) }
    override func mouseUp(with event: NSEvent) { pace(bounds.contains(convert(event.locationInWindow, from: nil)) ? 4 : 1) }
}

extension GuideWindow {
    /// Open on the screen under the cursor; NSScreen.main can be an asleep display.
    static func screenUnderCursor() -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
    }

    static func center(_ w: NSWindow) {
        if let vf = screenUnderCursor()?.visibleFrame {
            w.setFrameOrigin(NSPoint(x: vf.midX - w.frame.width / 2, y: vf.midY - w.frame.height / 2))
        } else {
            w.center()
        }
    }
}
