import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: FleetStore
    @State private var showingRestore = false

    private var agents: [FleetWindow] { store.snapshot?.windows.filter { $0.harness.isAgent } ?? [] }
    private var infra: [FleetWindow] { store.snapshot?.windows.filter { !$0.harness.isAgent && $0.state != .shell } ?? [] }
    private var shells: [FleetWindow] { store.snapshot?.windows.filter { $0.state == .shell } ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            Divider()
            fleetSection("Agents", windows: agents)
            fleetSection("Infra", windows: infra)
            if !shells.isEmpty {
                fleetSection("Idle shells", windows: shells)
            }
            Divider()
            footer
        }
        .padding(12)
        .frame(width: 340)
        .sheet(isPresented: $showingRestore) {
            RestoreView()
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let vitals = store.snapshot?.vitals, let envelope = store.envelope {
                HStack {
                    Label(String(format: "%.0f%% free", vitals.memFreePct), systemImage: "memorychip")
                    Spacer()
                    Label("swap \(Format.bytes(vitals.swapUsedBytes))", systemImage: "arrow.triangle.swap")
                }
                HStack {
                    Label(
                        vitals.onBattery
                            ? "Battery \(vitals.batteryPct.map { "\($0)%" } ?? "")"
                            : "AC Power",
                        systemImage: vitals.onBattery ? "battery.50" : "bolt.fill"
                    )
                    Spacer()
                    if !vitals.llmProcNames.isEmpty {
                        Label("LLM \(Format.bytes(vitals.llmRSSBytes))", systemImage: "cpu")
                            .foregroundStyle(.orange)
                    }
                }
                HStack {
                    Text("\(envelope.agentCount)/\(envelope.maxAgents) agents")
                        .fontWeight(.semibold)
                    Spacer()
                    Text(envelope.level.rawValue.uppercased())
                        .font(.caption.bold())
                        .foregroundStyle(levelColor(envelope.level))
                }
                ForEach(envelope.reasons, id: \.self) { reason in
                    Text("⚠ \(reason)").font(.caption).foregroundStyle(.red)
                }
            } else {
                Text("Collecting…").foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .labelStyle(.titleAndIcon)
    }

    // MARK: Fleet rows

    private func fleetSection(_ title: String, windows: [FleetWindow]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.bold()).foregroundStyle(.secondary)
            if windows.isEmpty {
                Text("—").font(.caption).foregroundStyle(.tertiary)
            }
            ForEach(windows) { window in
                FleetRow(window: window, onFocus: { focus(window) }, onReap: { reap(window) })
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 6) {
            if let error = store.lastError {
                Text("⚠ \(error)")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
            HStack {
                Button("Reap idle (\(shells.count))") { reapIdle() }
                    .disabled(shells.isEmpty)
                Spacer()
                Button("Kill LLM servers") { killLLM() }
                    .disabled(store.snapshot?.vitals.llmProcNames.isEmpty ?? true)
            }
            HStack {
                Button("Restore fleet…") { showingRestore = true }
                Spacer()
                Button("Refresh") { store.refresh() }
            }
            HStack {
                SettingsLink { Text("Settings…") }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .font(.caption)
    }

    // MARK: Actions

    private func levelColor(_ level: EnvelopeLevel) -> Color {
        switch level {
        case .green: return .green
        case .yellow: return .yellow
        case .red: return .red
        }
    }

    private func focus(_ window: FleetWindow) {
        try? FleetActions.focus(window)
    }

    private func reap(_ window: FleetWindow) {
        let message = "Kill tmux window \(window.sessionName):\(window.windowIndex) (\(window.windowName))? "
            + "Its process tree (\(Format.bytes(window.treeRSSBytes))) dies with it."
        guard FleetActions.confirm("Reap \(window.windowName)?", message, okButton: "Reap") else { return }
        try? FleetActions.reap(window)
        store.refresh()
    }

    private func reapIdle() {
        let names = shells.map(\.windowName).joined(separator: ", ")
        guard FleetActions.confirm("Reap \(shells.count) idle shells?", names, okButton: "Reap all") else { return }
        _ = FleetActions.reapIdleShells(shells)
        store.refresh()
    }

    private func killLLM() {
        let names = store.snapshot?.vitals.llmProcNames.joined(separator: ", ") ?? ""
        guard FleetActions.confirm("Kill local LLM servers?", names, okButton: "Kill") else { return }
        _ = FleetActions.killLLMServers()
        store.refresh()
    }
}

/// One fleet window row.
struct FleetRow: View {
    let window: FleetWindow
    let onFocus: () -> Void
    let onReap: () -> Void

    private var isProtected: Bool { FleetActions.protectedSessions.contains(window.sessionName) }

    var body: some View {
        HStack(spacing: 6) {
            Text(window.state.dot)
                .foregroundStyle(dotColor)
            Text(window.harness.glyph)
                .font(.caption2.bold())
                .frame(width: 26, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(window.windowName)
                    .font(.caption.bold())
                    .lineLimit(1)
                Text(window.paneTitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(Format.bytes(window.treeRSSBytes))
                    .font(.caption.monospacedDigit())
                Text(String(format: "%.0f%%", window.treeCPU))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Button(action: onFocus) { Image(systemName: "arrow.right.circle") }
                .buttonStyle(.borderless)
                .help("Focus in terminal")
            Button(action: onReap) { Image(systemName: "xmark.circle") }
                .buttonStyle(.borderless)
                .disabled(isProtected)
                .help(isProtected ? "Protected session" : "Reap window")
        }
    }

    private var dotColor: Color {
        switch window.state {
        case .working: return .green
        case .waiting: return .orange
        case .active: return .blue
        case .shell: return .gray
        case .infra: return .purple
        }
    }
}
