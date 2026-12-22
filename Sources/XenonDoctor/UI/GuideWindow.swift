import AppKit

/// The Stratos Xenon guide as formatted text: section headings, short bullets, button
/// names in bold, and three kinds of callout (do this, careful, why). Every line was
/// confirmed on the owner's pads or comes from the Cosmic Byte manual; nothing invented.
/// Shown in the Guide tab of the main window; this type only builds the text and the view.
enum GuideWindow {
    private enum Block {
        case h1(String)
        case h2(String)
        case p(String)
        case bullet(String)
        case doThis(String)
        case careful(String)
        case why(String)
        case link(String, String)
    }

    /// `**text**` marks a button name or key phrase, rendered bold in the accent color.
    /// The pad list comes from the registry, so an added pad shows up here too.
    private static var blocks: [Block] {
        var padLines: [Block] = Pads.known.map { p in
            let who = p.note.map { "\($0). " } ?? ""
            return .bullet("**\(p.mark)** pencil mark: \(who)Bluetooth address \(p.mac).")
        }
        padLines.append(.bullet("The Mac shows a pad under the name it was given when first paired."))
        padLines.append(.bullet("A third pad of the same model is added from a terminal: **XenonDoctor --add-pad MARK address**. The list lives in Library, Application Support, XenonDoctor, pads.json."))
        return [
        .h1("Stratos Xenon guide"),
        .p("Two pads, one Mac, one game. This page is everything you need when a pad misbehaves."),
        .link("github.com/alcatraz627/xenon-doctor", "https://github.com/alcatraz627/xenon-doctor"),

        .h2("Which pad is which"),
        ] + padLines + [

        .h2("Everyday"),
        .doThis("Turn on: press **PS** once. The light bar blinks, then goes solid within five seconds."),
        .doThis("Turn off: hold **PS** for about ten seconds until the light bar goes dark. Do this after closing the game."),
        .bullet("Launch Stardew Valley from Steam as usual. The game reads the pad directly."),
        .bullet("Factorio reads the pad directly too, once its input method is set to game controller. The Factorio row sets it with one click."),
        .bullet("Undertale cannot read a pad on a Mac. While Undertale is the front window, Xenon Doctor presses its keys for you. This needs the Accessibility switch on once; the Undertale row takes you there."),

        .h2("Undertale on the pad"),
        .bullet("**D-pad** or **left stick**: move. **Cross**: confirm (Z). **Circle**, **Square**, or hold **R2**: cancel, and skip text while held (X)."),
        .bullet("**Triangle** or click the **touchpad**: menu (C). **Options**: Enter. **Share**: fullscreen on and off (F4)."),

        .h2("Factorio on the pad"),
        .bullet("Factorio's hints use Xbox letters. On this pad **A** is Cross, **B** is Circle, **X** is Square, **Y** is Triangle."),
        .bullet("Left stick moves, right stick aims the cursor, click it to free the cursor. **Cross** builds and opens things, **Square** mines and uses, **Circle** clears the cursor or picks a pipette, **Triangle** opens your character."),
        .bullet("**L1** opens the quick panel, **R1** shoots, **Options** is the menu, **Share** is the map. **R2** with a button is the alternate action (R2 + Cross places a ghost)."),
        .bullet("Xenon Doctor adds what Factorio keeps on Steam Deck paddles: **L2 + R2 + left** copy, **L2 + R2 + right** paste, **L2 + Options** search, **L2 + R2 + Options** blueprint library, **L2 + R2 + Triangle** undo, **L2 + R2 + Square** redo. And for the two buttons Factorio leaves empty: click the **touchpad** to zoom in, **L2** + touchpad to zoom out, click **L3** for technology."),
        .bullet("The full chord table is on the Controller map tab, Factorio."),

        .h2("Pad blinks, shows connected, then drops"),
        .doThis("Hold **Share** and **PS** together for about four seconds until the light bar blinks fast, then let go. It connects and stays."),
        .bullet("You do not need to forget the pad in Bluetooth settings."),
        .why("After a crash or a forced restart the Mac loses the pad's service record, and the pad only hands it out while in pairing mode."),

        .h2("Two rules that keep it working"),
        .careful("Never use Steam's **Stop** button on a game. Quit the game from its own menu. The one time this Mac froze, Stop had just been used with a pad connected."),
        .careful("Xenon Doctor keeps Steam Input off for the games. If the Steam row ever goes yellow, click **Fix Steam settings** and nothing else; Steam quits and comes back on its own within a minute."),

        .h2("Pairing a pad to a new Mac"),
        .doThis("Open System Settings, Bluetooth. Hold **Share** and **PS** on the pad until the light bar blinks fast. Click **Connect** next to the pad when it appears."),
        .bullet("Pair the second pad the same way. Both can stay paired."),

        .h2("Modes"),
        .bullet("The pad has several modes. On a Mac it must be in PS4 mode, which is what it uses when paired as above."),
        .bullet("**Share** and **Options** held together for two seconds switches X-input and D-input. If the pad ever acts strangely, turn it off and on, then re-pair with **Share** and **PS**."),

        .h2("If nothing works"),
        .bullet("Charge the pad with its USB-C cable for half an hour, then try **Share** and **PS** again. A flat pad blinks and never connects."),
        .bullet("Open the **Button tester** tab. If buttons light there, the pad reaches the Mac and the problem is in Steam or the game."),

        .h2("Docs"),
        .link("Repository", "https://github.com/alcatraz627/xenon-doctor"),
        .link("README", "https://github.com/alcatraz627/xenon-doctor#readme"),
        .link("How it works and command modes", "https://github.com/alcatraz627/xenon-doctor/blob/main/docs/how-it-works.md"),
        .link("Releases", "https://github.com/alcatraz627/xenon-doctor/releases"),
        ]
    }

    private static let signs: [String: (String, NSColor)] = [
        "Cross": ("✕", .systemBlue), "Circle": ("○", .systemRed), "Square": ("□", .systemPink), "Triangle": ("△", .systemGreen),
    ]

    static func attributed() -> NSAttributedString {
        let out = NSMutableAttributedString()
        let body = NSFont.systemFont(ofSize: 13)
        let bold = NSFont.systemFont(ofSize: 13, weight: .semibold)

        func para(spacingBefore: CGFloat, spacingAfter: CGFloat, indent: CGFloat = 0, hang: CGFloat = 18) -> NSParagraphStyle {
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

        for b in blocks {
            switch b {
            case .h1(let t):
                let s = NSMutableAttributedString(string: t + "\n", attributes: [
                    .font: NSFont.systemFont(ofSize: 22, weight: .bold),
                    .foregroundColor: NSColor.labelColor,
                    .paragraphStyle: para(spacingBefore: 0, spacingAfter: 4),
                ])
                out.append(s)
            case .h2(let t):
                let s = NSMutableAttributedString(string: t.uppercased() + "\n", attributes: [
                    .font: NSFont.systemFont(ofSize: 11, weight: .bold),
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .kern: 1.2,
                    .paragraphStyle: para(spacingBefore: 18, spacingAfter: 6),
                ])
                out.append(s)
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
                line("•\t", .tertiaryLabelColor, t, .labelColor, style: para(spacingBefore: 0, spacingAfter: 4, indent: 8))
            case .doThis(let t):
                line("▶\t", .systemGreen, t, .labelColor, style: para(spacingBefore: 0, spacingAfter: 4, indent: 8))
            case .careful(let t):
                line("!\t", .systemOrange, t, .labelColor, style: para(spacingBefore: 0, spacingAfter: 4, indent: 8))
            case .why(let t):
                line("why\t", .tertiaryLabelColor, t, .secondaryLabelColor, style: para(spacingBefore: 0, spacingAfter: 4, indent: 8, hang: 32))
            }
        }
        return out
    }

    /// The guide as a scrolling page: the text, then the household's spinning mascot
    /// underneath it (an easter egg the owner asked for by name).
    static func scrollView() -> NSScrollView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 620, height: 680))
        let text = NSTextField(labelWithAttributedString: GuideWindow.attributed())
        text.lineBreakMode = .byWordWrapping
        text.maximumNumberOfLines = 0
        text.isSelectable = true
        text.allowsEditingTextAttributes = true
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let mascot = SpinningImageView(named: "beanu-boss", side: 240)
        let stack = NSStackView(views: [text, mascot])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 28
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 22, bottom: 30, right: 22)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)
        scroll.documentView = doc
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: doc.topAnchor),
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
            text.leadingAnchor.constraint(equalTo: stack.leadingAnchor, constant: 22),
            text.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -22),
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.autoresizingMask = [.width, .height]
        return scroll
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
