import AppKit
import ClaudeMacKit
import SwiftUI

/// The Settings window: the shared shell from ClaudeMacKit (live header, pages, theme and
/// size at the foot), with one grouped form per page.
final class SettingsWindow: NSObject, NSWindowDelegate {
    enum Page: String, CaseIterable, Identifiable {
        case general, appearance, updates, keyboard, about
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var symbol: String {
            switch self {
            case .general: return "gearshape.fill"
            case .appearance: return "paintbrush.fill"
            case .updates: return "arrow.down.circle.fill"
            case .keyboard: return "keyboard.fill"
            case .about: return "info.circle.fill"
            }
        }
        var tint: Color {
            switch self {
            case .general: return .gray
            case .appearance: return .blue
            case .updates: return .green
            case .keyboard: return .orange
            case .about: return .indigo
            }
        }
    }

    private var window: NSWindow?
    private let model: XenonModel
    private let selection = PageSelection()

    init(model: XenonModel) { self.model = model }

    func show(_ page: Page = .general) {
        selection.page = page
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 540),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Xenon Doctor Settings"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 600, height: 400)
            w.delegate = self
            w.contentViewController = NSHostingController(rootView: SettingsView(model: model, selection: selection))
            w.setContentSize(NSSize(width: 720, height: 540))
            MainActor.assumeIsolated { DockPresence.decorate(w) }
            window = w
        }
        GuideWindow.center(window!)
        MainActor.assumeIsolated { DockPresence.windowOpened() }
        window?.makeKeyAndOrderFront(nil)
    }

    var isVisible: Bool { window?.isVisible ?? false }

    func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated { DockPresence.windowClosed() }
    }

    /// The view alone, for `--snapshot`.
    static func view(model: XenonModel, page: Page) -> some View {
        let s = PageSelection()
        s.page = page
        return SettingsView(model: model, selection: s)
    }
}

final class PageSelection: ObservableObject {
    @Published var page: SettingsWindow.Page? = .general
}

struct SettingsView: View {
    @ObservedObject var model: XenonModel
    @ObservedObject var selection: PageSelection
    @ObservedObject var prefs = Prefs.shared

    static let facts = SettingsKit.Facts(
        name: "Xenon Doctor", line: "Two pads, four games, one click to fix",
        version: Updater.currentVersion, repo: URL(string: "https://github.com/\(Updater.repo)")!,
        places: [.init("App", "app", Bundle.main.bundlePath),
                 .init("Pads", "gamecontroller", Pads.userFile.path),
                 .init("Settings", "gearshape", "~/Library/Preferences/\(Bundle.main.bundleIdentifier ?? "XenonDoctor").plist")])

    var body: some View {
        SettingsKit.Shell(Self.facts, pages: SettingsWindow.Page.allCases.map { .init($0.rawValue, $0.title, $0.symbol, $0.tint) },
                          chosen: Binding(get: { (selection.page ?? .general).rawValue }, set: { selection.page = .init(rawValue: $0) }),
                          look: look, size: size, icon: { LivePads(model: model) }, back: { waves }) { id in
            Group {
                switch SettingsWindow.Page(rawValue: id) ?? .general {
                case .general: GeneralPage()
                case .appearance: AppearancePage(model: model, look: look, size: size)
                case .updates: UpdatesPage(model: model)
                case .keyboard: KeyboardPage()
                case .about:
                    SettingsKit.About(Self.facts, icon: { LivePads(model: model) }, back: { waves }) { updater }
                }
            }
            .font(.system(size: 13 * prefs.textSize.scale))
            .scrollContentBackground(.hidden)   // a form paints its own, a shade off the page
        }
        .environment(\.settingsKitScale, prefs.textSize.scale)
        .frame(minWidth: 640 * prefs.textSize.scale, minHeight: 420 * prefs.textSize.scale)
    }

    private var look: Binding<SettingsKit.Look> {
        Binding(get: { .init(rawValue: prefs.look.rawValue) ?? .system }, set: { prefs.look = .init(rawValue: $0.rawValue) ?? .system })
    }
    private var size: Binding<SettingsKit.Size> {
        Binding(get: { .init(rawValue: prefs.textSize.rawValue) ?? .medium }, set: { prefs.textSize = .init(rawValue: $0.rawValue) ?? .medium })
    }

    /// One wave as high as the pad's battery, one that rises while a game is played.
    private var waves: some View {
        SettingsKit.Backdrop(levels: [LivePads.battery(model.snapshot) ?? 0.25, model.snapshot?.playing == true ? 0.8 : 0.35],
                             tints: [.systemGreen, .systemBlue])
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

    static func connected(_ snap: ChainSnapshot?, _ pad: KnownPad) -> Bool {
        guard let s = snap?.state(.pad), s.ok else { return false }
        return s.detail.contains(pad.mark)
    }
    /// "SQUARE connected, battery 85%" as 0.85, or nil when no pad says.
    static func battery(_ snap: ChainSnapshot?) -> Double? {
        guard let s = snap?.state(.pad), s.ok, let r = s.detail.range(of: "battery ") else { return nil }
        return Double(s.detail[r.upperBound...].prefix { $0.isNumber }).map { $0 / 100 }
    }

    var body: some View {
        GeometryReader { g in
            let d = g.size.width * 0.17
            Image(nsImage: NSApp.applicationIconImage ?? NSImage()).resizable()
                .overlay(alignment: .bottom) {
                    HStack(spacing: d * 0.35) {
                        ForEach(Pads.known, id: \.mac) { pad in
                            Circle().fill(Self.connected(model.snapshot, pad) ? Color.green : Color(white: 0.45))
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
    @State private var inSwitcher = DockPresence.showsInSwitcher

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $inSwitcher) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show in Dock and app switcher")
                        Text("While a Xenon Doctor window is open. macOS shows the two together.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onChange(of: inSwitcher) { _, on in MainActor.assumeIsolated { DockPresence.showsInSwitcher = on } }
            } header: {
                Label("Window", systemImage: "macwindow").foregroundStyle(.gray)
            }
            Section {
                ForEach(Pads.registry.pads, id: \.mac) { pad in
                    LabeledContent {
                        Text(pad.mac).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(pad.mark)
                            if let n = pad.note { Text(n).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                Text("To add or remove a pad, run XenonDoctor --add-pad or --remove-pad in Terminal.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Label("Controllers", systemImage: "gamecontroller.fill").foregroundStyle(.gray)
            }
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
                        .help("System follows the Mac's light or dark setting")
                    LabeledContent { SettingsKit.SizePicker($size) } label: { Label("Text size", systemImage: "textformat.size") }
                    Text("Applies to the panel, the hover card, the Status tab and this window.")
                        .font(.caption).foregroundStyle(.secondary)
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
                .help("Beta also offers pre-releases")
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
        case .failed(let why): return "Check failed: \(why)"
        }
    }
}

struct KeyboardPage: View {
    @ObservedObject var prefs = Prefs.shared
    @State private var drafts: [Prefs.Action: String] = [:]
    @State private var problem: String?

    private let fixed: [(String, String)] = [
        ("Cmd-,", "Settings"),
        ("Cmd-Q", "Quit Xenon Doctor"),
        ("Cmd-W", "Close the window"),
        ("Cmd-1 to Cmd-4", "Pick a tab in the window"),
        ("Ctrl-Tab", "Next tab; with Shift, the one before"),
        ("Esc", "Close the panel"),
    ]

    var body: some View {
        Form {
            Section {
                ForEach(Prefs.Action.allCases) { a in
                    LabeledContent {
                        HStack(spacing: 4) {
                            Text("Cmd-").foregroundStyle(.secondary)
                            TextField("", text: binding(a))
                                .frame(width: 34)
                                .multilineTextAlignment(.center)
                                .onSubmit { save(a) }
                                .help("Type one letter or digit")
                        }
                    } label: {
                        Label(a.title, systemImage: a.symbol)
                    }
                }
                if let problem { Text(problem).font(.caption).foregroundStyle(.red) }
                HStack {
                    Text("Works while the panel is open.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset to defaults") { prefs.resetKeys(); drafts = [:]; problem = nil }
                        .help("Back to Cmd-O, Cmd-T, Cmd-M and Cmd-G")
                }
            } header: {
                Label("Panel shortcuts, changeable", systemImage: "keyboard.fill").foregroundStyle(.orange)
            }
            Section {
                ForEach(fixed, id: \.0) { k, what in
                    LabeledContent(what) { Text(k).font(.system(.body, design: .monospaced)).foregroundStyle(.secondary) }
                }
            } header: {
                Label("Standard shortcuts", systemImage: "command").foregroundStyle(.orange)
            }
        }
        .formStyle(.grouped)
    }

    private func binding(_ a: Prefs.Action) -> Binding<String> {
        Binding(get: { drafts[a] ?? prefs.key(a).uppercased() },
                set: { v in drafts[a] = String(v.suffix(1)).uppercased(); save(a) })
    }

    private func save(_ a: Prefs.Action) {
        guard let d = drafts[a], !d.isEmpty else { return }
        if let why = prefs.setKey(a, d) {
            problem = why
        } else {
            problem = nil
            drafts[a] = nil
        }
    }
}
