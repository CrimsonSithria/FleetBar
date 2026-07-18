import Foundation
import AppKit

/// Control-plane actions. Destructive operations are exact-name only and
/// refuse protected targets — no fuzzy matching, ever.
enum FleetActions {
    /// Sessions that must never be reaped from the UI.
    static let protectedSessions: Set<String> = [
        "claude-home", "Codex-home", "infra-home",
    ]

    /// LLM server process patterns the battery panic-button may kill.
    /// ("Ollama" capital = the .app wrapper, "ollama" = its runner child.)
    static let llmKillPatterns = ["llama-server", "llama-cli", "ollama", "Ollama", "LM Studio"]

    enum ActionError: Error, CustomStringConvertible {
        case protected(String)
        case attached(String)
        case failed(String)

        var description: String {
            switch self {
            case .protected(let name): return "\(name) is protected"
            case .attached(let name): return "\(name) has an attached client"
            case .failed(let what): return what
            }
        }
    }

    /// Bring a window forward: select it in every attached viewer session
    /// (each Ghostty tab attaches to its own viewer), then raise Ghostty.
    static func focus(_ window: FleetWindow, tmux: String = Shell.path("tmux")) throws {
        guard !window.viewers.isEmpty else {
            throw ActionError.failed("no session shows \(window.windowName)")
        }
        for viewer in window.viewers where viewer != window.sessionName {
            Shell.run(tmux, ["select-window", "-t", "\(viewer):\(window.windowIndex)"])
        }
        Shell.run(tmux, ["select-window", "-t", "\(window.sessionName):\(window.windowIndex)"])
        Shell.run("/usr/bin/open", ["-a", "Ghostty"])
    }

    /// Kill one window (kills it for the whole session group).
    static func reap(_ window: FleetWindow, allowAttached: Bool = false, tmux: String = Shell.path("tmux")) throws {
        guard !protectedSessions.contains(window.sessionName) else {
            throw ActionError.protected(window.sessionName)
        }
        guard allowAttached || !window.anyAttached else {
            throw ActionError.attached(window.windowName)
        }
        let result = Shell.run(tmux, ["kill-window", "-t", "\(window.sessionName):\(window.windowIndex)"])
        guard result.exitCode == 0 else {
            throw ActionError.failed("tmux kill-window \(window.sessionName):\(window.windowIndex) failed")
        }
    }

    /// Reap every bare-shell window in the fleet group (finished-but-unreaped).
    static func reapIdleShells(_ windows: [FleetWindow], tmux: String = Shell.path("tmux")) -> [String] {
        var reaped: [String] = []
        for window in windows where window.state == .shell {
            if (try? reap(window, tmux: tmux)) != nil {
                reaped.append(window.windowName)
            }
        }
        return reaped
    }

    /// Battery panic button: kill local LLM servers by exact process pattern.
    static func killLLMServers() -> [String] {
        var killed: [String] = []
        for pattern in llmKillPatterns {
            if Shell.run("/usr/bin/pkill", ["-f", pattern]).exitCode == 0 {
                killed.append(pattern)
            }
        }
        return killed
    }

    /// Confirmation dialog that works from a menu-bar-only (LSUIElement) app.
    @MainActor
    static func confirm(_ title: String, _ message: String, okButton: String = "OK") -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: okButton)
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }
}
