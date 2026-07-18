import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @AppStorage("refreshInterval") private var refreshInterval = 4.0
    @AppStorage("launchAtLogin") private var launchAtLogin = false
    @AppStorage("showInDock") private var showInDock = false

    var body: some View {
        Form {
            Picker("Refresh interval", selection: $refreshInterval) {
                Text("2s").tag(2.0)
                Text("4s").tag(4.0)
                Text("10s").tag(10.0)
                Text("30s").tag(30.0)
            }
            Toggle("Show in Dock (survives a full menu bar)", isOn: $showInDock)
                .onChange(of: showInDock) { _, enabled in
                    FleetActions.showDockIcon(enabled)
                }
            Toggle("Launch at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, enabled in
                    try? SMAppService.mainApp.toggle(enabled)
                }
            Text("Envelope thresholds are compiled from the 2026-07-17 crash post-mortem (EnvelopeEngine). Edit there, not here.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(width: 380)
    }
}

private extension SMAppService {
    func toggle(_ enabled: Bool) throws {
        if enabled { try register() } else { try unregister() }
    }
}
