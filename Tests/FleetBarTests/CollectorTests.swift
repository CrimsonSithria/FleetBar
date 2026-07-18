import XCTest
@testable import FleetBar

final class CollectorTests: XCTestCase {
    private func fixture(_ name: String) -> String {
        let url = Bundle.module.url(forResource: name, withExtension: "txt", subdirectory: "Fixtures")
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else {
            XCTFail("missing fixture \(name).txt")
            return ""
        }
        return text
    }

    // MARK: tmux inventory

    func testParsePanesFromLiveFixture() {
        let panes = TmuxInventory.parsePanes(fixture("tmux-panes"))
        XCTAssertEqual(panes.count, 6)
        let codexPane = panes.first { $0.windowName == "api-1" }
        XCTAssertEqual(codexPane?.paneCommand, "codex")
        XCTAssertEqual(codexPane?.group, "fleet")
    }

    func testGroupedSessionsDedupeToOneWindow() {
        // Same window @9 visible in `fleet` and two v-* viewer sessions.
        let text = """
        fleet\tfleet\t@9\t9\tapi-1\t%37\t45594\tcodex\t[ . ] Action Required | demo-api\t0
        v-api-1\tfleet\t@9\t9\tapi-1\t%37\t45594\tcodex\t[ . ] Action Required | demo-api\t1
        v-api-2\tfleet\t@9\t9\tapi-1\t%37\t45594\tcodex\t[ . ] Action Required | demo-api\t0
        """
        let windows = TmuxInventory.windows(from: TmuxInventory.parsePanes(text))
        XCTAssertEqual(windows.count, 1)
        XCTAssertEqual(windows[0].raw.session, "fleet") // non-v-* canonical
        XCTAssertEqual(windows[0].viewers.count, 3)
        XCTAssertTrue(windows[0].anyAttached)
    }

    // MARK: state classification

    func testStateClassifier() {
        XCTAssertEqual(
            StateClassifier.classify(paneTitle: "[ . ] Action Required | demo-api", paneCommand: "codex", harness: .codex),
            .waiting)
        XCTAssertEqual(
            StateClassifier.classify(paneTitle: "[ ! ] Action Required | demo-api", paneCommand: "codex", harness: .codex),
            .waiting)
        XCTAssertEqual(
            StateClassifier.classify(paneTitle: "⠐ build docs", paneCommand: "bash", harness: .claude),
            .working)
        XCTAssertEqual(
            StateClassifier.classify(paneTitle: "✳ editor", paneCommand: "env", harness: .claude),
            .working)
        XCTAssertEqual(
            StateClassifier.classify(paneTitle: "devuser_mbp", paneCommand: "zsh", harness: .shell),
            .shell)
        XCTAssertEqual(
            StateClassifier.classify(paneTitle: "some title", paneCommand: "python", harness: .infra),
            .infra)
    }

    // MARK: process tree

    func testProcessTreeFromLiveFixture() {
        let tree = ProcessTree.parse(fixture("ps-snapshot"))
        XCTAssertGreaterThan(tree.procs.count, 500)
        let wholeSystem = tree.subtreeTotals(root: 1)
        XCTAssertGreaterThan(wholeSystem.members.count, 500)
        XCTAssertGreaterThan(wholeSystem.rss, 1_073_741_824) // >1 GB under launchd
    }

    func testSubtreeAttributesChildrenToRoot() {
        let text = """
          100     1  10000  1.0 zsh
          200   100 500000  5.0 claude
          300   200 300000  0.5 node /mcp/context7
          301   200 200000  0.5 node /mcp/gitnexus
          400     1   5000  0.0 unrelated
        """
        let tree = ProcessTree.parse(text)
        let totals = tree.subtreeTotals(root: 100)
        // zsh(10MB) + claude(500MB) + 2 MCP servers(300MB+200MB) = 1,010,000 KB;
        // pid 400 ("unrelated") stays out of the tree.
        XCTAssertEqual(totals.rss, Int64(1_010_000) * 1024)
        XCTAssertEqual(totals.members.count, 4)
    }

    func testHarnessClassification() {
        func proc(_ comm: String) -> ProcessTree.Proc {
            ProcessTree.Proc(pid: 1, ppid: 0, rssBytes: 0, cpu: 0, comm: comm)
        }
        XCTAssertEqual(ProcessTree.classifyHarness(members: [proc("zsh"), proc("claude")]), .claude)
        XCTAssertEqual(ProcessTree.classifyHarness(members: [proc("zsh"), proc("codex")]), .codex)
        XCTAssertEqual(ProcessTree.classifyHarness(members: [proc("zsh"), proc("kimi")]), .kimi)
        XCTAssertEqual(ProcessTree.classifyHarness(members: [proc("zsh"), proc("ollama serve")]), .llm)
        XCTAssertEqual(ProcessTree.classifyHarness(members: [proc("zsh"), proc("bash")]), .shell)
        XCTAssertEqual(ProcessTree.classifyHarness(members: [proc("Python")]), .infra)
    }

    // MARK: vitals parsers

    func testVitalsParsersOnLiveFixtures() {
        let memFree = VitalsParser.memFreePct(fromMemoryPressure: fixture("memory-pressure"))
        XCTAssertNotNil(memFree)
        XCTAssertGreaterThan(memFree ?? 0, 0)
        XCTAssertLessThanOrEqual(memFree ?? 0, 100)

        let swap = VitalsParser.swapUsedBytes(fromSysctl: fixture("swapusage"))
        XCTAssertEqual(swap, Int64(11503.69 * 1_048_576))

        let power = VitalsParser.power(fromPmset: fixture("pmset-batt"))
        XCTAssertFalse(power.onBattery)
        XCTAssertEqual(power.pct, 98)
    }

    func testPmsetOnBattery() {
        let text = """
        Now drawing from 'Battery Power'
         -InternalBattery-0 (id=1000000)\t41%; discharging; 3:12 remaining present: true
        """
        let power = VitalsParser.power(fromPmset: text)
        XCTAssertTrue(power.onBattery)
        XCTAssertEqual(power.pct, 41)
    }

    // MARK: collection failure diagnosis

    func testDiagnoseCatchesLocaleMangledOutput() {
        // What tmux returns in a C locale: exit 0, tabs and ✳/⠐ sanitized to "_".
        let mangled = """
        fleet_fleet_@37_9_api-1_%37_45594_codex_[ ! ] Action Required | demo-api_0
        fleet_fleet_@38_0_lab-1_%38_46981_zsh__ worker-1_0
        """
        XCTAssertNotNil(TmuxInventory.diagnose(stdout: mangled, exitCode: 0, stderr: ""))

        // Healthy output: no error.
        XCTAssertNil(TmuxInventory.diagnose(stdout: fixture("tmux-panes"), exitCode: 0, stderr: ""))

        // Dead tmux server: surfaced, not silent.
        XCTAssertNotNil(TmuxInventory.diagnose(
            stdout: "", exitCode: 1, stderr: "no server running on /private/tmp/tmux-501/default"))

        // Empty stdout + exit 0 must not false-alarm.
        XCTAssertNil(TmuxInventory.diagnose(stdout: "", exitCode: 0, stderr: ""))
    }
}
