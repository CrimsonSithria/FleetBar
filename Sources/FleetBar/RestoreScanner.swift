import Foundation

/// A session found on disk that can be resumed (per agent-fleet-restore-after-reboot).
struct RestorableSession: Identifiable, Sendable, Hashable {
    enum Kind: String, Sendable { case claude, codex, kimi }
    let id: String          // resume id (Kimi keeps its session_ prefix)
    let kind: Kind
    let cwd: String
    let lastActivity: Date
    let label: String

    var resumeCommand: String {
        switch kind {
        case .claude: return "claude --resume \(id)"
        case .codex: return "codex resume \(id)"
        case .kimi: return "kimi -S \(id)"
        }
    }
}

/// Scans the three on-disk session stores for recently-active sessions.
enum RestoreScanner {
    static func scan(maxAge: TimeInterval = 24 * 3600, now: Date = Date()) -> [RestorableSession] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return claudeSessions(home: home, maxAge: maxAge, now: now)
             + codexSessions(home: home, maxAge: maxAge, now: now)
             + kimiSessions(home: home, maxAge: maxAge, now: now)
    }

    private static func fresh(_ url: URL, maxAge: TimeInterval, now: Date) -> Date? {
        guard let mtime = try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date,
              now.timeIntervalSince(mtime) <= maxAge else { return nil }
        return mtime
    }

    private static func firstKB(_ url: URL, _ bytes: Int = 8192) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        let data = handle.readData(ofLength: bytes)
        return String(decoding: data, as: UTF8.self)
    }

    private static func jsonStringField(_ field: String, in text: String) -> String? {
        guard let range = text.range(of: "\"\(field)\""),
              let colon = text[range.upperBound...].firstIndex(of: ":") else { return nil }
        let rest = text[text.index(after: colon)...].drop(while: { $0 == " " })
        guard rest.first == "\"" else { return nil }
        let inner = rest.dropFirst()
        guard let end = inner.firstIndex(of: "\"") else { return nil }
        return String(inner[..<end])
    }

    /// ~/.claude/projects/<encoded-cwd>/<uuid>.jsonl — skip agent-team workers
    /// (first user message starts with <teammate-message>).
    static func claudeSessions(home: URL, maxAge: TimeInterval, now: Date) -> [RestorableSession] {
        let root = home.appendingPathComponent(".claude/projects")
        guard let projects = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }
        var out: [RestorableSession] = []
        for project in projects {
            guard let files = try? FileManager.default.contentsOfDirectory(at: project, includingPropertiesForKeys: nil) else { continue }
            for file in files where file.pathExtension == "jsonl" {
                guard let mtime = fresh(file, maxAge: maxAge, now: now) else { continue }
                let head = firstKB(file)
                if head.contains("<teammate-message") { continue } // team workers: lead respawns them
                let cwd = jsonStringField("cwd", in: head)
                    ?? "/" + project.lastPathComponent.dropFirst().replacingOccurrences(of: "-", with: "/")
                let uuid = file.deletingPathExtension().lastPathComponent
                out.append(RestorableSession(id: uuid, kind: .claude, cwd: cwd, lastActivity: mtime,
                                             label: URL(fileURLWithPath: cwd).lastPathComponent))
            }
        }
        return out
    }

    /// ~/.codex/sessions/YYYY/MM/DD/rollout-<ts>-<uuid>.jsonl
    static func codexSessions(home: URL, maxAge: TimeInterval, now: Date) -> [RestorableSession] {
        let root = home.appendingPathComponent(".codex/sessions")
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        var out: [RestorableSession] = []
        for case let file as URL in enumerator where file.lastPathComponent.hasPrefix("rollout-") && file.pathExtension == "jsonl" {
            guard let mtime = fresh(file, maxAge: maxAge, now: now) else { continue }
            let head = firstKB(file)
            let cwd = jsonStringField("cwd", in: head) ?? home.path
            let base = file.deletingPathExtension().lastPathComponent
            let uuid = base.split(separator: "-").suffix(5).joined(separator: "-") // rollout-<ts>-<uuid>
            out.append(RestorableSession(id: uuid, kind: .codex, cwd: cwd, lastActivity: mtime,
                                         label: URL(fileURLWithPath: cwd).lastPathComponent))
        }
        return out
    }

    /// ~/.kimi-code/session_index.jsonl — sessionId → workDir; resume needs the session_ prefix.
    static func kimiSessions(home: URL, maxAge: TimeInterval, now: Date) -> [RestorableSession] {
        let index = home.appendingPathComponent(".kimi-code/session_index.jsonl")
        guard let text = try? String(contentsOf: index, encoding: .utf8) else { return [] }
        var out: [RestorableSession] = []
        for line in text.split(separator: "\n") {
            guard let sessionID = jsonStringField("sessionId", in: String(line)),
                  let workDir = jsonStringField("workDir", in: String(line)) else { continue }
            // Session dirs live under sessions/wd_*/session_<uuid>; use the session dir mtime as recency.
            let sessionsRoot = home.appendingPathComponent(".kimi-code/sessions")
            var mtime: Date? = nil
            if let wdDirs = try? FileManager.default.contentsOfDirectory(at: sessionsRoot, includingPropertiesForKeys: nil) {
                for wd in wdDirs {
                    let candidate = wd.appendingPathComponent(sessionID)
                    if FileManager.default.fileExists(atPath: candidate.path) {
                        mtime = fresh(candidate, maxAge: maxAge, now: now)
                        break
                    }
                }
            }
            guard let mtime else { continue }
            let id = sessionID.hasPrefix("session_") ? sessionID : "session_\(sessionID)"
            out.append(RestorableSession(id: id, kind: .kimi, cwd: workDir, lastActivity: mtime,
                                         label: URL(fileURLWithPath: workDir).lastPathComponent))
        }
        return out
    }
}

/// Spawns restorable sessions into tmux with the restore skill's guards:
/// staggered (MCP thundering-herd), env -u CLAUDECODE, failure-visible wrapper.
enum RestoreSpawner {
    static func spawn(_ sessions: [RestorableSession], into target: String = "fleet",
                      tmux: String = Shell.path("tmux")) {
        if Shell.run(tmux, ["has-session", "-t", target]).exitCode != 0 {
            Shell.run(tmux, ["new-session", "-d", "-s", target])
        }
        for (index, session) in sessions.enumerated() {
            if index > 0 { Thread.sleep(forTimeInterval: 3) } // stagger: MCP stacks boot per session
            let name = "\(session.kind.rawValue)-\(session.label)"
                .replacingOccurrences(of: " ", with: "-")
            let cmd = "cd '\(session.cwd)' && env -u CLAUDECODE \(session.resumeCommand) "
                    + "|| (echo '*** resume failed ***'; exec zsh)"
            Shell.run(tmux, ["new-window", "-t", target, "-n", name, cmd])
        }
    }
}
