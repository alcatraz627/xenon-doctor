import Foundation
import os

/// One-line debug notes to stderr, on only when XENON_TRACE is set in the environment.
/// Read them with `open -n XenonDoctor.app --stderr /path/to/file --args --window`.
enum Trace {
    /// What went wrong, kept by macOS for later and read with
    /// `log show --last 1d --predicate 'subsystem == "dev.xenondoctor.menubar"'`.
    /// Only for a fault that explains a row, and said once when it starts and once when it ends.
    static let faults = Logger(subsystem: "dev.xenondoctor.menubar", category: "faults")

    static let enabled = ProcessInfo.processInfo.environment["XENON_TRACE"] != nil

    static func log(_ line: String) {
        guard enabled else { return }
        FileHandle.standardError.write(("[xenon] " + line + "\n").data(using: .utf8)!)
    }
}
