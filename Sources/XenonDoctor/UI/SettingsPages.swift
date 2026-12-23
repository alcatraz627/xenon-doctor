import AppKit
import ClaudeMacKit
import SwiftUI

/// The pages of the window's Settings tab.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, appearance, updates, keyboard
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .appearance: return "paintbrush.fill"
        case .updates: return "arrow.down.circle.fill"
        case .keyboard: return "keyboard.fill"
        }
    }
    var tint: Color {
        switch self {
        case .general: return .gray
        case .appearance: return .blue
        case .updates: return .green
        case .keyboard: return .orange
        }
    }
}

enum Xenon {
    /// The app's name to macOS. A copy run from the build folder has no bundle to read it from.
    static let id = "dev.xenondoctor.menubar"

    /// True when no other copy runs, from the app or from the build folder.
    static func onlyCopy(in folder: URL) -> Bool { SingleInstance.claim(in: folder, id: id) }

    static let facts = SettingsKit.Facts(
        name: "Xenon Doctor", line: "Keeps your pads working in three games",
        version: Updater.currentVersion, repo: URL(string: "https://github.com/\(Updater.repo)")!,
        places: [.init("App", "app", Bundle.main.bundlePath),
                 .init("Pads", "gamecontroller", Pads.userFile.path),
                 .init("Settings", "gearshape", "~/Library/Preferences/\(Bundle.main.bundleIdentifier ?? "XenonDoctor").plist")])
}

/// The top of the window: the banner with the pads, the state, theme, size and what the
/// app costs, and the tabs.
struct WindowBar: View {
    @ObservedObject var model: XenonModel
    @ObservedObject var place: WindowPlace
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        SettingsKit.TopBar(Xenon.facts, state: state, tone: tone, tabs: tabs, settings: DoctorWindow.settings, place: $place.id,
                           look: prefs.kitLook, size: $prefs.textSize, search: DoctorWindow.search, icon: { LivePads(model: model) },
                           back: { PadShapes(battery: LivePads.battery(model.snapshot), playing: model.snapshot?.playing == true, words: words) })
            .environment(\.settingsKitScale, prefs.textSize.text())
    }

    /// The state's own colour, as the menu bar icon has it.
    private var tone: Color { model.snapshot.map { Color(nsColor: $0.severity.color) } ?? .secondary }

    /// Status wears the same colour, so a chosen tab is never green over a broken chain.
    private var tabs: [SettingsKit.Page] {
        DoctorWindow.pages.map { $0.id == "status" ? .init($0.id, $0.title, $0.symbol, tone) : $0 }
    }

    /// The next step, or the game being played.
    private var state: String {
        guard let s = model.snapshot else { return "Checking" }
        return s.playing ? "Playing \(s.game?.title ?? "")" : s.title
    }

    /// How far across the banner its icon and words reach, for the shapes to fade behind them.
    private var words: CGFloat {
        let k = prefs.textSize.text()
        func wide(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight) -> CGFloat {
            (s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size * k, weight: weight)]).width
        }
        return 65 * k + max(wide(Xenon.facts.name, 15, .semibold), wide(state, 11.5, .regular) + 12 * k)
    }
}

/// The tabs drawn with SwiftUI: the pages of Settings, and About.
struct WindowPage: View {
    @ObservedObject var model: XenonModel
    @ObservedObject var place: WindowPlace
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        Group {
            if place.id == "about" {
                // The shapes are in the banner just above.
                SettingsKit.About(Xenon.facts, icon: { LivePads(model: model) }, back: { Color.clear }) { updater }
            } else {
                switch SettingsPage(rawValue: place.id) ?? .general {
                case .general: GeneralPage(model: model)
                case .appearance: AppearancePage(model: model, look: prefs.kitLook, size: $prefs.textSize)
                case .updates: UpdatesPage(model: model)
                case .keyboard: KeyboardPage()
                }
            }
        }
        .finds(DoctorWindow.search)
        .font(.system(size: 13 * prefs.textSize.text()))
        .scrollContentBackground(.hidden)   // a form paints its own, a shade off the window
        .environment(\.settingsKitScale, prefs.textSize.text())
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .id(place.id).transition(.opacity)
        .animation(Motion.fast, value: place.id)
    }

    /// The app's own updater, which also installs what it finds.
    @ViewBuilder private var updater: some View {
        switch model.update {
        case .checking, .downloading: ProgressView().controlSize(.small)
        case .available(let r): Button("Update to \(r.tag)", action: model.onInstallUpdate).controlSize(.small)
        case .failed: Button("Try again", action: model.onCheckUpdates).controlSize(.small)
        case .upToDate:
            Label("Up to date", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .idle: Button("Check for updates", action: model.onCheckUpdates).controlSize(.small)
        }
    }
}

/// The app's icon with a light for each pad in the list, lit when that pad is connected.
struct LivePads: View {
    @ObservedObject var model: XenonModel

    /// The pad as it is now, or nil when it is off.
    static func on(_ snap: ChainSnapshot?, _ pad: KnownPad) -> PadOn? {
        snap?.state(.pad)?.pads.first { $0.mark == pad.mark }
    }
    /// The charge of the pad that will run out first, 0 to 1, or nil when no pad says.
    static func battery(_ snap: ChainSnapshot?) -> Double? {
        snap?.state(.pad)?.pads.compactMap { $0.charge?.percent }.min().map { Double($0) / 100 }
    }

    var body: some View {
        GeometryReader { g in
            let d = g.size.width * 0.17
            Image(nsImage: NSApp.applicationIconImage ?? NSImage()).resizable()
                .overlay(alignment: .bottom) {
                    HStack(spacing: d * 0.35) {
                        ForEach(Pads.known, id: \.mac) { pad in
                            Circle().fill(Self.on(model.snapshot, pad) != nil ? Color.green : Color(white: 0.45))
                                .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: d * 0.12))
                                .frame(width: d, height: d)
                        }
                    }
                    .offset(y: d * 0.2)
                }
        }
        .accessibilityHidden(true)
    }
}

struct GeneralPage: View {
    @ObservedObject var model: XenonModel
    @State private var inSwitcher = DockPresence.showsInSwitcher

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $inSwitcher) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show in Dock and app switcher")
                        Text("While a Xenon Doctor window is open. macOS shows the two together.")
                            .font(.system(size: Prefs.shared.size(11))).foregroundStyle(.secondary)
                    }
                }
                .onChange(of: inSwitcher) { _, on in MainActor.assumeIsolated { DockPresence.showsInSwitcher = on } }
                .setting("dock")
            } header: {
                Label("Window", systemImage: "macwindow").foregroundStyle(.gray)
            }
            PadsSection(model: model)
        }
        .formStyle(.grouped)
    }
}

struct AppearancePage: View {
    @ObservedObject var model: XenonModel
    @Binding var look: SettingsKit.Look
    @Binding var size: SettingsKit.Size

    var body: some View {
        VStack(spacing: 0) {
            // The real hover card, so a change shows on what it changes.
            HoverCard(model: model)
                .padding(.vertical, 16).frame(maxWidth: .infinity)
                .modifier(SettingsKit.Surface())
                .padding(.horizontal, 20).padding(.top, 12)
            Form {
                Section {
                    LabeledContent { SettingsKit.LookPicker($look) } label: { Label("Theme", systemImage: "circle.lefthalf.filled") }
                        .help("System follows the Mac's light or dark setting").setting("theme")
                    LabeledContent { SettingsKit.SizePicker($size) } label: { Label("Text size", systemImage: "textformat.size") }.setting("size")
                    Text("Applies to the panel, the hover card and this window.")
                        .font(.system(size: Prefs.shared.size(11))).foregroundStyle(.secondary)
                } header: {
                    Label("Look", systemImage: "paintbrush.fill").foregroundStyle(.blue)
                }
            }
            .formStyle(.grouped)
        }
    }
}

struct UpdatesPage: View {
    @ObservedObject var model: XenonModel
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: Updater.currentVersion)
                Picker("Channel", selection: $prefs.channel) {
                    ForEach(Prefs.Channel.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Beta also offers pre-releases").setting("channel")
                LabeledContent("Last checked") {
                    if let d = model.lastUpdateCheck {
                        Text(Ago.text(d)).help(Ago.absolute(d))
                    } else {
                        Text("never").foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Checks", value: "daily at 3 PM")
                LabeledContent("State") {
                    HStack(spacing: 5) {
                        if model.update == .checking || model.update == .downloading { ProgressView().controlSize(.mini) }
                        Text(stateText).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Spacer()
                    if case .available(let r) = model.update {
                        Button("Update to \(r.tag) and relaunch", action: model.onInstallUpdate)
                            .buttonStyle(.borderedProminent)
                            .help("Downloads it, swaps the app in place and reopens it")
                    }
                    Button("Check now", action: model.onCheckUpdates)
                        .disabled(model.update == .checking || model.update == .downloading)
                        .help(model.update == .downloading ? "Wait for the download to finish" : "Ask GitHub for a newer version")
                }
                .setting("check")
            } header: {
                Label("Updates", systemImage: "arrow.down.circle.fill").foregroundStyle(.green)
            }
        }
        .formStyle(.grouped)
    }

    private var stateText: String {
        switch model.update {
        case .idle: return "Not checked yet"
        case .checking: return "Checking"
        case .upToDate: return "Up to date"
        case .downloading: return "Downloading"
        case .available(let r): return "\(r.tag) is ready"
        case .failed(let why): return why
        }
    }
}

struct KeyboardPage: View {
    @ObservedObject var prefs = Prefs.shared
    @State private var refused: (action: Prefs.Action, why: String)?
    init(refused: (Prefs.Action, String)? = nil) { _refused = State(initialValue: refused) }

    private let fixed: [(String, String)] = [
        ("⌘,", "Settings"),
        ("⌘F", "Search Settings"),
        ("⌘Q", "Quit Xenon Doctor"),
        ("⌘W", "Close the window"),
        ("⌘1 to ⌘6", "Pick a tab in the window"),
        ("⌃Tab, ⌃⇧Tab", "Next tab, the one before"),
        ("⌘+, ⌘−, ⌘0", "Text size"),
        ("esc", "Close the panel"),
    ]

    var body: some View {
        Form {
            Section {
                ForEach(Prefs.Action.allCases) { a in
                    LabeledContent {
                        HStack(spacing: 10) {
                            // Beside its key, where there is always room, so nothing moves.
                            if let r = refused, r.action == a { Text(r.why).font(.system(size: prefs.size(11))).foregroundStyle(.red) }
                            KeyRecorder(key: prefs.key(a), name: a.title) { typed in
                                refused = prefs.setKey(a, typed).map { (a, $0) }
                            }
                        }
                    } label: {
                        Label { Text(a.title) } icon: { Image(systemName: a.symbol).frame(width: prefs.size(22)) }
                    }
                    .setting("key-\(a.rawValue)")
                }
                HStack {
                    Text("Works while the panel is open.").font(.system(size: Prefs.shared.size(11))).foregroundStyle(.secondary)
                    Spacer()
                    Button { prefs.resetKeys(); refused = nil } label: {
                        Label("Reset", systemImage: "arrow.counterclockwise").padding(.horizontal, 8).padding(.vertical, 4)
                    }
                    .buttonStyle(SoftButton()).help("Back to ⌘O, ⌘T, ⌘M and ⌘G")
                }
            } header: {
                Label("Panel shortcuts, changeable", systemImage: "keyboard.fill").foregroundStyle(.orange)
            }
            Section {
                ForEach(fixed, id: \.0) { k, what in
                    LabeledContent(what) { Text(k).foregroundStyle(.secondary) }
                }
            } header: {
                Label("Standard shortcuts", systemImage: "command").foregroundStyle(.orange).setting("keys")
            }
        }
        .formStyle(.grouped)
    }
}

/// A shortcut drawn as one key. A press on it waits for the next key, which takes its
/// place; esc, or a press elsewhere, leaves it as it was.
struct KeyRecorder: View {
    let key: String, name: String
    let onKey: (String) -> Void
    @ObservedObject var prefs = Prefs.shared
    @State private var watch: Any?
    @State private var over = false

    var body: some View {
        let waiting = watch != nil
        Button { waiting ? stop() : listen() } label: {
            Text(waiting ? "Press a key" : "⌘\(key.uppercased())")
                .font(.system(size: prefs.size(13), weight: .semibold, design: .rounded))
                .foregroundStyle(waiting ? Color.accentColor : .primary)
                .padding(.horizontal, 10).frame(minWidth: prefs.size(46), minHeight: prefs.size(24))
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(over ? 0.16 : 0.09)))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(waiting ? Color.accentColor : .primary.opacity(0.22)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .help(waiting ? "esc keeps it" : "Change this key")
        .accessibilityLabel("\(name) shortcut, command \(key.uppercased())")
        .onDisappear(perform: stop)
        // A closed window keeps its views, and the next key would be taken from the panel.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func listen() {
        watch = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { e in
            if e.type == .leftMouseDown {
                if !over { stop() }   // a press on the key itself is the button's to answer
                return e
            }
            stop()
            if e.keyCode != 53 { onKey(e.charactersIgnoringModifiers ?? "") }
            return nil
        }
    }

    private func stop() {
        if let watch { NSEvent.removeMonitor(watch) }
        watch = nil
    }
}

extension Prefs {
    /// The theme as the shared picker holds it.
    var kitLook: Binding<SettingsKit.Look> {
        Binding(get: { .init(rawValue: self.look.rawValue) ?? .system }, set: { self.look = .init(rawValue: $0.rawValue) ?? .system })
    }
}
