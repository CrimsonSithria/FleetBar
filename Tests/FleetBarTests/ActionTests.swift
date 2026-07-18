import XCTest
@testable import FleetBar

final class ActionTests: XCTestCase {
    private func window(session: String, attached: Bool) -> FleetWindow {
        FleetWindow(
            windowID: "@999", sessionName: session, windowIndex: 3, windowName: "test-win",
            panePID: 0, paneCommand: "zsh", paneTitle: "", harness: .shell, state: .shell,
            treeRSSBytes: 0, treeCPU: 0, viewers: [session], anyAttached: attached
        )
    }

    func testProtectedSessionRefused() {
        XCTAssertThrowsError(try FleetActions.reap(window(session: "claude-home", attached: false))) { error in
            XCTAssertEqual(String(describing: error), "claude-home is protected")
        }
        XCTAssertThrowsError(try FleetActions.reap(window(session: "infra-home", attached: false)))
    }

    func testAttachedRefusedUnlessAllowed() {
        XCTAssertThrowsError(try FleetActions.reap(window(session: "fleet", attached: true))) { error in
            XCTAssertEqual(String(describing: error), "test-win has an attached client")
        }
    }

    /// Real end-to-end reap: disposable tmux session dies, and only it.
    func testReapDisposableSession() throws {
        let tmux = Shell.path("tmux")
        let name = "reaptest-\(Int(Date().timeIntervalSince1970))"
        guard Shell.run(tmux, ["new-session", "-d", "-s", name]).exitCode == 0 else {
            throw XCTSkip("tmux server unavailable")
        }
        defer { _ = Shell.run(tmux, ["kill-session", "-t", name]) } // no-op if already reaped

        let indexText = Shell.run(tmux, ["list-windows", "-t", name, "-F", "#{window_index}"]).stdout
        let index = Int(indexText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        var target = window(session: name, attached: false)
        target = FleetWindow(
            windowID: target.windowID, sessionName: name, windowIndex: index,
            windowName: target.windowName, panePID: 0, paneCommand: "zsh", paneTitle: "",
            harness: .shell, state: .shell, treeRSSBytes: 0, treeCPU: 0,
            viewers: [name], anyAttached: false
        )
        XCTAssertNoThrow(try FleetActions.reap(target))

        let remaining = Shell.run(tmux, ["list-sessions", "-F", "#{session_name}"]).stdout
        XCTAssertFalse(remaining.split(separator: "\n").contains(where: { $0 == Substring(name) }))
    }
}
