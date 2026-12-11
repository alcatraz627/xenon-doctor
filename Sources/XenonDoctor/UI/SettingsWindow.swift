import AppKit
import ClaudeMacKit
import SwiftUI

/// The Settings window, laid out like System Settings: a translucent sidebar of pages
/// under a header card, and one grouped form per page.
final class SettingsWindow: NSObject, NSWindowDelegate {
    enum Page: String, CaseIterable, Identifiable {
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

    private var window: NSWindow?
    private let model: XenonModel
    private let selection = PageSelection()

    init(model: XenonModel) { self.model = model }

    func show(_ page: Page = .general) {
        selection.page = page
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 460),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Xenon Doctor Settings"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 600, height: 400)
            w.delegate = self
            w.contentViewController = NSHostingController(rootView: SettingsView(model: model, selection: selection))
            w.setContentSize(NSSize(width: 660, height: 460))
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

    private var page: SettingsWindow.Page { selection.page ?? .general }

    /// A plain sidebar beside the page, as sys-monitor does it, rather than a split view:
    /// a split view moves the title into a toolbar and the app icon beside it disappears.
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                PageTitle(page: page)
                    .padding(.horizontal, 20)
                    .padding(.top, 40)   // below the title bar, which keeps the app icon and title
                Group {
                    switch page {
                    case .general: GeneralPage()
                    case .appearance: AppearancePage()
                    case .updates: UpdatesPage(model: model)
                    case .keyboard: KeyboardPage()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 600, minHeight: 400)
        .ignoresSafeArea(.container, edges: .top)
    }

    /// The pages, on the system's translucent sidebar material, under the header card.
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            headerCard.padding(.bottom, 8)
            ForEach(SettingsWindow.Page.allCases) { p in
                Button { selection.page = p } label: {
                    HStack(spacing: 9) {
                        Image(systemName: p.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(p.tint.gradient))
                        Text(p.title)
                            .font(.system(size: 13))
                            .foregroundStyle(page == p ? Color.white : Color.primary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(page == p ? Color.accentColor : Color.clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(p.title)
                .accessibilityAddTraits(page == p ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 40)   // clears the window buttons in the see-through title bar
        .frame(width: 210)
        .frame(maxHeight: .infinity)
        .background(VisualEffect(material: .sidebar).ignoresSafeArea())
    }

    /// Not a page: the app's icon, name and version, so the sidebar opens on who this is.
    private var headerCard: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                .resizable().frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("Xenon Doctor").font(.system(size: 13, weight: .semibold))
                Text("Settings · v\(Updater.currentVersion)").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}

private struct PageTitle: View {
    let page: SettingsWindow.Page
    var body: some View {
        Text(page.title).font(.title2.weight(.semibold))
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
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        Form {
            Section {
                Picker("Appearance", selection: $prefs.look) {
                    ForEach(Prefs.Look.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("System follows the Mac's light or dark setting")
                Picker("Text size", selection: $prefs.textSize) {
                    ForEach(Prefs.TextSize.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text("Applies to the panel, the hover card and the Status tab.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Label("Look", systemImage: "paintbrush.fill").foregroundStyle(.blue)
            }
        }
        .formStyle(.grouped)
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
