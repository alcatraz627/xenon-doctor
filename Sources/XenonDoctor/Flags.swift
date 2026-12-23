import Foundation

/// The words the program answers to in a terminal. Anything else gets this list and no app,
/// so a slip of the keyboard never starts one.
enum Flags {
    /// Each with how many words may follow it and what it does.
    static let all: [(name: String, takes: Int, usage: String)] = [
        ("--status", 0, "every row as text; exit 1 when any is not fine"),
        ("--repair", 1, "KIND: one repair, then every row again"),
        ("--timings", 0, "how long each check takes"),
        ("--pads", 0, "the pads in the list"),
        ("--add-pad", 3, "MARK ADDRESS [NOTE]: add a pad"),
        ("--remove-pad", 1, "MARK: take a pad off the list"),
        ("--check-update", 0, "compare with the latest release"),
        ("--update", 0, "install the latest release; --force installs the same one again"),
        ("--window", 0, "open the window on Status"),
        ("--tester", 0, "open it on the button tester"),
        ("--map", 1, "[factorio|undertale]: open it on the controller map"),
        ("--guide", 0, "open it on the guide"),
        ("--settings", 0, "open it on Settings"),
        ("--panel", 0, "open the panel"),
        ("--menu", 0, "the same"),
        ("--self-test", 0, "check the app's own logic"),
        ("--snapshot", 1, "DIR: draw every screen to pictures"),
        ("--measure", 2, "SCREEN SECONDS [--pad]: what one screen costs"),
        ("--unpin", 0, "take back the Steam settings, for tests"),
        ("--help", 0, "this list"),
    ]
    /// Said beside one of those, or beside nothing.
    static let extras: [(name: String, takes: Int, usage: String)] = [
        ("--no-repairs", 0, "leave Steam, the login session and the key mapper alone"),
        ("--light", 0, "light, for this run"), ("--dark", 0, "dark, for this run"),
        ("--frame", 1, "WIDTHxHEIGHT: the window's size"),
        ("--force", 0, "with --update"), ("--pad", 0, "with --measure: a made-up pad"),
    ]

    static var usage: String {
        func lines(_ of: [(name: String, takes: Int, usage: String)]) -> String {
            of.map { "  \($0.name.padding(toLength: 16, withPad: " ", startingAt: 0))\($0.usage)" }.joined(separator: "\n")
        }
        return "XenonDoctor with no flag starts the app. One of:\n\(lines(all))\nand with it:\n\(lines(extras))"
    }

    /// The first word that means nothing here, or nil. macOS adds words of its own when it
    /// opens an app (`-NSDocumentRevisionsDebugMode YES`, `-psn_0_1`); those are let by.
    static func unknown(in args: [String]) -> String? {
        var i = 0
        while i < args.count {
            let a = args[i]
            i += 1
            if a == "-h" { continue }
            if ["-NS", "-Apple", "-psn"].contains(where: a.hasPrefix) {
                if !a.hasPrefix("-psn"), i < args.count, !args[i].hasPrefix("-") { i += 1 }
                continue
            }
            guard let f = (all + extras).first(where: { $0.name == a }) else { return a }
            var left = f.takes
            while left > 0, i < args.count, !args[i].hasPrefix("--") { (i, left) = (i + 1, left - 1) }
        }
        return nil
    }

    /// The same words with what to do in front, wherever it was typed.
    static func ordered(_ args: [String]) -> [String] {
        guard let i = args.firstIndex(where: { a in a == "-h" || all.contains { $0.name == a } }) else { return args }
        return Array(args[i...] + args[..<i])
    }
}
