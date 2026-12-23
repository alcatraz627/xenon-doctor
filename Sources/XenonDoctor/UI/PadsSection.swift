import AppKit
import SwiftUI

/// The pads as Settings edits them: the list, the controllers this Mac has paired that are
/// not on it, and the mark being typed for each. Kept for the whole run, so a half-typed
/// mark is still there after the window closes.
final class PadList: ObservableObject {
    static let shared = PadList()

    enum Found: Equatable { case looking, none, noList, some([PadProbe.Stranger]) }

    @Published private(set) var pads: [KnownPad] = []
    @Published var found = Found.looking
    @Published var marks: [String: String] = [:]
    /// Why the last mark was refused, and whose it was.
    @Published private(set) var problem: (mac: String, words: String)?
    /// Told after a change, so every row is read again.
    var onChange: () -> Void = {}
    /// Off while pictures are drawn, which must not ask macOS about Bluetooth.
    var looks = true
    private var looking = false

    /// Asks macOS again. It can take its time, or never answer, so it runs away from the
    /// main thread and one at a time.
    func look() {
        pads = Pads.known
        guard looks, !looking else { return }
        looking = true
        DispatchQueue.global(qos: .userInitiated).async {
            let list = PadProbe.strangers()
            DispatchQueue.main.async {
                self.looking = false
                self.found = list.map { $0.isEmpty ? .none : .some($0) } ?? .noList
            }
        }
    }

    func add(_ s: PadProbe.Stranger) {
        change(s.mac) { try Pads.add(mark: marks[s.mac] ?? "", mac: s.mac, note: nil) }
        if problem == nil { marks[s.mac] = nil }
    }

    func forget() { problem = nil }

    func remove(_ pad: KnownPad) { change(pad.mac) { try Pads.remove(mark: pad.mark) } }

    private func change(_ mac: String, _ work: () throws -> Void) {
        do { try work(); problem = nil } catch {
            problem = (mac, (error as? Pads.RegistryError)?.words ?? "Not saved: \(error.localizedDescription)")
            return
        }
        look()
        onChange()
    }
}

/// The Controllers part of Settings: each pad with its charge, a way to take it off the
/// list, and the paired controllers that can be put on it.
struct PadsSection: View {
    @ObservedObject var model: XenonModel
    @ObservedObject var list = PadList.shared
    @ObservedObject var prefs = Prefs.shared
    @State private var removing: KnownPad?

    var body: some View {
        Section {
            ForEach(list.pads, id: \.mac) { known($0) }
            switch list.found {
            case .looking: LabeledContent("New controllers") { ProgressView().controlSize(.small) }
            case .some(let new): ForEach(new) { stranger($0) }
            case .none, .noList:
                LabeledContent(list.found == .none ? "No other controller paired" : "Bluetooth gave no list of devices") {
                    Button { NSWorkspace.shared.open(GoThere(kind: .openBluetooth).url) } label: {
                        Label("Bluetooth settings", systemImage: "arrow.up.right.square").padding(.horizontal, 8).padding(.vertical, 4)
                    }
                    .buttonStyle(SoftButton()).help("Pair one there first")
                }
                .foregroundStyle(.secondary)
            }
        } header: {
            Label("Controllers", systemImage: "gamecontroller.fill").foregroundStyle(.gray).setting("pads")
        }
        .onAppear { list.look() }
        // Back from pairing one in Bluetooth settings.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in list.look() }
        .confirmationDialog("Remove \(removing?.mark ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { pad in
            Button("Remove \(pad.mark)", role: .destructive) { list.remove(pad) }
        } message: { _ in
            Text("The Mac keeps it paired. Its row, its battery and Reconnect stop here.")
        }
    }

    private func known(_ pad: KnownPad) -> some View {
        LabeledContent {
            HStack(spacing: 12) {
                let on = LivePads.on(model.snapshot, pad)
                if let c = on?.charge { BatteryView(charge: c, height: prefs.size(13)) } else if model.snapshot != nil {
                    Text(on == nil ? "Away" : "On").foregroundStyle(.secondary)
                }
                Text(pad.mac).font(.system(size: prefs.size(11), design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                Button { removing = pad } label: { Image(systemName: "trash").frame(width: 26, height: 22) }
                    .buttonStyle(SoftButton(tint: .red)).help("Remove from the list").accessibilityLabel("Remove \(pad.mark)")
            }
        } label: {
            names(pad.mark, pad.note)
            if list.problem?.mac == pad.mac { refused }
        }
    }

    private func stranger(_ s: PadProbe.Stranger) -> some View {
        LabeledContent {
            HStack(spacing: 8) {
                Text(s.mac).font(.system(size: prefs.size(11), design: .monospaced)).foregroundStyle(.secondary)
                TextField("", text: Binding(get: { list.marks[s.mac] ?? "" }, set: { list.marks[s.mac] = $0 }), prompt: Text("Its mark"))
                    .textFieldStyle(.roundedBorder).multilineTextAlignment(.leading).labelsHidden()
                    .frame(width: prefs.size(100)).onSubmit { list.add(s) }.accessibilityLabel("Mark for \(s.name)")
                Button { list.add(s) } label: { Label("Add", systemImage: "plus").padding(.horizontal, 8).padding(.vertical, 4) }
                    .buttonStyle(SoftButton(lit: true)).disabled((list.marks[s.mac] ?? "").isEmpty)
            }
        } label: {
            // The reason takes the place of the second line, so nothing moves.
            if list.problem?.mac == s.mac { Text(s.name); refused } else { names(s.name, "Paired, not in the list") }
        }
    }

    @ViewBuilder private func names(_ first: String, _ second: String?) -> some View {
        Text(first)
        if let second { Text(second).font(.system(size: prefs.size(11))).foregroundStyle(.secondary) }
    }
    private var refused: some View { Text(list.problem?.words ?? "").font(.system(size: prefs.size(11))).foregroundStyle(.red) }
}
