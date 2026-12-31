import Foundation

/// Builds a PID tree from one `ps -A -o pid=,ppid=,rss=,pcpu=,comm=` snapshot
/// and sums the whole subtree of any root — this is what attributes MCP
/// server children to the agent window that spawned them.
struct ProcessTree: Sendable {
    struct Proc: Sendable {
        let pid: Int
        let ppid: Int
        let rssBytes: Int64
        let cpu: Double
        let comm: String
    }

    let procs: [Int: Proc]
    let children: [Int: [Int]]

    static func parse(_ text: String) -> ProcessTree {
        var procs: [Int: Proc] = [:]
        var children: [Int: [Int]] = [:]
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 5,
                  let pid = Int(parts[0]),
                  let ppid = Int(parts[1]),
                  let rssKB = Int64(parts[2]),
                  let cpu = Double(parts[3]) else { continue }
            let comm = parts[4...].joined(separator: " ")
            procs[pid] = Proc(pid: pid, ppid: ppid, rssBytes: rssKB * 1024, cpu: cpu, comm: comm)
            children[ppid, default: []].append(pid)
        }
        return ProcessTree(procs: procs, children: children)
    }

    /// Sum RSS/CPU of root and every descendant (MCP stacks, helpers, shells).
    func subtreeTotals(root: Int) -> (rss: Int64, cpu: Double, members: [Proc]) {
        var rss: Int64 = 0
        var cpu: Double = 0
        var members: [Proc] = []
        var stack = [root]
        var visited = Set<Int>()
        while let pid = stack.popLast() {
            guard visited.insert(pid).inserted, let proc = procs[pid] else { continue }
            rss += proc.rssBytes
            cpu += proc.cpu
            members.append(proc)
            stack.append(contentsOf: children[pid] ?? [])
        }
        return (rss, cpu, members)
    }

    /// Harness from the commands anywhere in the window's subtree.
    static func classifyHarness(members: [Proc]) -> Harness {
        let comms = members.map { $0.comm.lowercased() }
        func any(_ needles: [String]) -> Bool {
            comms.contains { c in needles.contains { c.contains($0) } }
        }
        if any(["llama-server", "llama-cli", "ollama", "lm studio"]) { return .llm }
        if any(["claude"]) { return .claude }
        if any(["codex"]) { return .codex }
        if any(["kimi"]) { return .kimi }
        if any(["virtualization", "utm", "qemu"]) { return .infra }
        if any(["python", "node", "ruby"]) { return .infra }
        let shells: Set<String> = ["zsh", "bash", "sh", "env", "tmux"]
        if comms.allSatisfy({ c in shells.contains((c as NSString).lastPathComponent) }) { return .shell }
        return .other
    }

    /// Local LLM servers anywhere on the system (not tied to a window).
    /// Match on the executable basename so e.g. LM Studio's bundled
    /// chrome_crashpad_handler doesn't show up as its own entry.
    func llmProcesses() -> [Proc] {
        procs.values.filter { proc in
            let base = (proc.comm as NSString).lastPathComponent.lowercased()
            return base.contains("llama-server") || base.contains("llama-cli")
                || base.contains("ollama") || base.contains("lm studio")
        }
    }
}
