import Foundation

/// Parses `tmux list-panes -a` output and dedupes grouped (viewer) sessions
/// into one FleetWindow per real window.
enum TmuxInventory {
    /// Field order emitted by LocalTmuxBackend's list-panes format string.
    struct RawPane {
        let session: String
        let group: String
        let windowID: String
        let windowIndex: Int
        let windowName: String
        let panePID: Int
        let paneCommand: String
        let paneTitle: String
        let sessionAttached: Bool
    }

    static let formatString = "#{session_name}\t#{session_group}\t#{window_id}\t#{window_index}\t#{window_name}\t#{pane_id}\t#{pane_pid}\t#{pane_current_command}\t#{pane_title}\t#{session_attached}"

    static func parsePanes(_ text: String) -> [RawPane] {
        text.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 10,
                  let windowIndex = Int(f[3]),
                  let panePID = Int(f[6]) else { return nil }
            return RawPane(
                session: f[0],
                group: f[1],
                windowID: f[2],
                windowIndex: windowIndex,
                windowName: f[4],
                panePID: panePID,
                paneCommand: f[7],
                paneTitle: f[8],
                sessionAttached: f[9] != "0"
            )
        }
    }

    /// Collapse panes into one row per real window. Grouped sessions share
    /// windows, so the same windowID appears once per viewer session.
    static func windows(from panes: [RawPane]) -> [(raw: RawPane, viewers: [String], anyAttached: Bool)] {
        var byWindow: [String: [RawPane]] = [:]
        var order: [String] = []
        for pane in panes {
            if byWindow[pane.windowID] == nil { order.append(pane.windowID) }
            byWindow[pane.windowID, default: []].append(pane)
        }
        return order.compactMap { wid in
            guard let rows = byWindow[wid], let first = rows.first else { return nil }
            // Canonical session: prefer a non-viewer ("v-*") name so rows are stable.
            let sessions = rows.map(\.session)
            let canonical = sessions.first(where: { !$0.hasPrefix("v-") }) ?? first.session
            let canonicalRow = rows.first(where: { $0.session == canonical }) ?? first
            return (
                raw: canonicalRow,
                viewers: sessions.sorted(),
                anyAttached: rows.contains(where: { $0.sessionAttached })
            )
        }
    }
    /// Detects silent collection failures. The nasty one: in a C locale tmux
    /// exits 0 but sanitizes tab separators and title glyphs to underscores,
    /// producing non-empty output that parses to zero panes.
    static func diagnose(stdout: String, exitCode: Int32, stderr: String) -> String? {
        if exitCode != 0 {
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return "tmux exited \(exitCode): \(detail.isEmpty ? "no message" : detail)"
        }
        let hasRows = stdout.contains(where: \.isNewline) || !stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasRows && parsePanes(stdout).isEmpty {
            return "tmux output unparseable (locale sanitization? missing UTF-8 LANG)"
        }
        return nil
    }
}

/// Classifies a window's live state from its title and harness.
/// Title markers observed in the wild:
///   - leading braille spinner (U+2800–U+28FF) or "✳"  → working
///   - "Action Required" (any bracket glyph: [ ! ], [ . ]) → waiting
enum StateClassifier {
    static func classify(paneTitle: String, paneCommand: String, harness: Harness) -> AgentState {
        if harness == .llm || harness == .infra { return .infra }
        if harness == .shell { return .shell }
        if paneTitle.contains("Action Required") || paneTitle.contains("Permission") {
            return .waiting
        }
        if let first = paneTitle.unicodeScalars.first,
           (0x2800...0x28FF).contains(first.value) || paneTitle.contains("✳") {
            return .working
        }
        return .active
    }
}
