import SwiftUI
import AppKit

/// Escape hatch for a crowded/notched menu bar: Dock mode gives FleetBar a
/// real window + Dock icon (`open fleetbar://show` or click the Dock icon), so the
/// panel is reachable even when macOS drops the status item for lack of space.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panelWindow: NSWindow?

    /// MenuBarExtra content is LAZY (created on first menu open), so startup
    /// work must not live in its onAppear — polling and Dock policy start here.
    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: ["showInDock": true])
        FleetStore.shared.startPolling()
        let showInDock = UserDefaults.standard.bool(forKey: "showInDock")
        NSLog("FleetBar: didFinishLaunching, showInDock=\(showInDock)")
        if showInDock {
            FleetActions.showDockIcon(true)
        }
    }

    /// Dock icon click (and `open -a` while running) → show the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        FleetActions.showDockIcon(true)
        showPanel()
        return false
    }

    /// `open fleetbar://show` — deterministic activation for an agent app.
    func application(_ application: NSApplication, open urls: [URL]) {
        FleetActions.showDockIcon(true)
        showPanel()
    }

    func showPanel() {
        if panelWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 380, height: 560),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "FleetBar"
            window.contentView = NSHostingView(
                rootView: ContentView().environmentObject(FleetStore.shared)
            )
            window.isReleasedWhenClosed = false
            // Glass: let the ContentView's .ultraThinMaterial blur the desktop.
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.center()
            panelWindow = window
        }
        panelWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

extension FleetActions {
    /// Toggle Dock icon / Cmd-Tab presence at runtime (LSUIElement stays true;
    /// this is the activation policy, reversible without relaunch).
    static func showDockIcon(_ show: Bool) {
        let ok = NSApp.setActivationPolicy(show ? .regular : .accessory)
        NSLog("FleetBar: setActivationPolicy(\(show ? "regular" : "accessory")) -> \(ok), policy now \(NSApp.activationPolicy().rawValue)")
        if show { NSApp.activate(ignoringOtherApps: true) }
    }
}
