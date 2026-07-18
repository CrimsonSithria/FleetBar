import Foundation

/// Cloud seam: v1 ships LocalTmuxBackend; phase 2 adds SupabaseBackend
/// (optional remote backend) publishing the same Codable FleetSnapshot.
protocol FleetBackend: Sendable {
    func collect() -> FleetSnapshot
}

/// Collects one snapshot from tmux + ps + system vitals. Pure-shell data
/// sources; safe to call off the main thread.
struct LocalTmuxBackend: FleetBackend {
    let tmuxPath: String

    init(tmuxPath: String = Shell.path("tmux")) {
        self.tmuxPath = tmuxPath
    }

    func collect() -> FleetSnapshot {
        let tmuxResult = Shell.run(tmuxPath, ["list-panes", "-a", "-F", TmuxInventory.formatString])
        let panes = TmuxInventory.parsePanes(tmuxResult.stdout)
        let collectorError = TmuxInventory.diagnose(
            stdout: tmuxResult.stdout, exitCode: tmuxResult.exitCode, stderr: tmuxResult.stderr
        )
        let psText = Shell.run("/bin/ps", ["-A", "-o", "pid=,ppid=,rss=,pcpu=,comm="]).stdout
        let tree = ProcessTree.parse(psText)

        let windows: [FleetWindow] = TmuxInventory.windows(from: panes).map { item in
            let totals = tree.subtreeTotals(root: item.raw.panePID)
            let harness = ProcessTree.classifyHarness(members: totals.members)
            return FleetWindow(
                windowID: item.raw.windowID,
                sessionName: item.raw.session,
                windowIndex: item.raw.windowIndex,
                windowName: item.raw.windowName,
                panePID: item.raw.panePID,
                paneCommand: item.raw.paneCommand,
                paneTitle: item.raw.paneTitle,
                harness: harness,
                state: StateClassifier.classify(
                    paneTitle: item.raw.paneTitle,
                    paneCommand: item.raw.paneCommand,
                    harness: harness
                ),
                treeRSSBytes: totals.rss,
                treeCPU: totals.cpu,
                viewers: item.viewers,
                anyAttached: item.anyAttached
            )
        }

        let vitals = collectVitals(tree: tree)
        return FleetSnapshot(timestamp: Date(), windows: windows, vitals: vitals,
                             collectorError: collectorError)
    }

    private func collectVitals(tree: ProcessTree) -> SystemVitals {
        let memFree = VitalsParser.memFreePct(
            fromMemoryPressure: Shell.run("/usr/bin/memory_pressure", []).stdout
        ) ?? 100
        let swap = VitalsParser.swapUsedBytes(
            fromSysctl: Shell.run("/usr/sbin/sysctl", ["vm.swapusage"]).stdout
        ) ?? 0
        let power = VitalsParser.power(fromPmset: Shell.run("/usr/bin/pmset", ["-g", "batt"]).stdout)
        let llms = tree.llmProcesses()
        return SystemVitals(
            memFreePct: memFree,
            swapUsedBytes: swap,
            onBattery: power.onBattery,
            batteryPct: power.pct,
            llmRSSBytes: llms.reduce(0) { $0 + $1.rssBytes },
            llmProcNames: Array(Set(llms.map { ($0.comm as NSString).lastPathComponent })).sorted()
        )
    }
}
