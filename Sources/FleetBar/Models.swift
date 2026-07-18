import Foundation

/// What kind of workload owns a tmux window's process tree.
enum Harness: String, Codable, Sendable, CaseIterable {
    case claude, codex, kimi, shell, llm, infra, other

    var glyph: String {
        switch self {
        case .claude: return "C"
        case .codex: return "Cx"
        case .kimi: return "K"
        case .shell: return "$"
        case .llm: return "LLM"
        case .infra: return "⚙︎"
        case .other: return "?"
        }
    }

    /// Agent harnesses that count against the fleet envelope.
    var isAgent: Bool { self == .claude || self == .codex || self == .kimi }
}

/// Live state of one fleet window.
enum AgentState: String, Codable, Sendable {
    case working          // agent present, spinner/activity marker in title
    case waiting          // "Action Required" / permission prompt in title
    case active           // agent present, no marker (fallback)
    case shell            // bare shell — agent exited, window unreaped
    case infra            // non-agent workload (LLM server, VM, daemon)

    var dot: String {
        switch self {
        case .working: return "●"
        case .waiting: return "◐"
        case .active: return "●"
        case .shell: return "○"
        case .infra: return "■"
        }
    }
}

/// One real tmux window (grouped viewer sessions deduped into a single row).
struct FleetWindow: Identifiable, Codable, Sendable, Hashable {
    let windowID: String       // tmux window_id (@N) — stable across grouped sessions
    let sessionName: String    // canonical session (non-v-* preferred)
    let windowIndex: Int
    let windowName: String
    let panePID: Int
    let paneCommand: String
    let paneTitle: String
    let harness: Harness
    var state: AgentState
    var treeRSSBytes: Int64    // whole process tree rooted at panePID
    var treeCPU: Double
    var viewers: [String]      // every session (incl. v-* viewers) showing this window
    var anyAttached: Bool

    var id: String { windowID }
}

struct SystemVitals: Codable, Sendable {
    var memFreePct: Double
    var swapUsedBytes: Int64
    var onBattery: Bool
    var batteryPct: Int?
    var llmRSSBytes: Int64
    var llmProcNames: [String]
}

struct FleetSnapshot: Codable, Sendable {
    var timestamp: Date
    var windows: [FleetWindow]
    var vitals: SystemVitals
    var collectorError: String? = nil

    var agentCount: Int { windows.filter { $0.harness.isAgent }.count }
    var fleetRSSBytes: Int64 { windows.reduce(0) { $0 + $1.treeRSSBytes } }
    var idleShells: [FleetWindow] { windows.filter { $0.state == .shell } }
}

enum EnvelopeLevel: String, Codable, Sendable, Comparable {
    case green, yellow, red
    private var rank: Int { self == .green ? 0 : self == .yellow ? 1 : 2 }
    static func < (a: EnvelopeLevel, b: EnvelopeLevel) -> Bool { a.rank < b.rank }
}

struct EnvelopeStatus: Codable, Sendable {
    var level: EnvelopeLevel
    var agentCount: Int
    var maxAgents: Int        // soft cap for current power profile
    var reasons: [String]
}

/// Byte formatting helpers.
enum Format {
    static func bytes(_ b: Int64) -> String {
        let gb = Double(b) / 1_073_741_824
        if gb >= 1 { return String(format: "%.1fG", gb) }
        let mb = Double(b) / 1_048_576
        if mb >= 1 { return String(format: "%.0fM", mb) }
        return String(format: "%.0fK", Double(b) / 1024)
    }
}
