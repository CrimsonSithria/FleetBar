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
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    fleetSection("Agents", windows: agents)
                    fleetSection("Infra", windows: infra)
                    if !shells.isEmpty {
                        fleetSection("Idle shells", windows: shells)
                    }
                }
            }
            .frame(maxHeight: 420)
            footer
        }
        .padding(14)
        .frame(width: 364)
        .background(.ultraThinMaterial)
        .sheet(isPresented: $showingRestore) {
            RestoreView()
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let vitals = store.snapshot?.vitals, let envelope = store.envelope {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(envelope.agentCount) agents")
                        .font(.title3.bold())
                    Text(profileCaption(vitals))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(envelope.level.rawValue.uppercased())
                        .font(.caption2.bold())
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(levelColor(envelope.level).opacity(0.25), in: Capsule())
                        .foregroundStyle(levelColor(envelope.level))
                }
                EnvelopeGauge(level: envelope.level,
                              fraction: min(1, Double(envelope.agentCount) / Double(max(1, envelope.maxAgents))))
                HStack(spacing: 12) {
                    Label(String(format: "%.0f%%", vitals.memFreePct), systemImage: "memorychip")
                    Label(Format.bytes(vitals.swapUsedBytes), systemImage: "arrow.triangle.swap")
                    Label(
                        vitals.onBattery ? "\(vitals.batteryPct.map { "\($0)%" } ?? "")" : "AC",
                        systemImage: vitals.onBattery ? "battery.50" : "bolt.fill"
                    )
                    if !vitals.llmProcNames.isEmpty {
                        Label(Format.bytes(vitals.llmRSSBytes), systemImage: "cpu")
                            .foregroundStyle(.orange)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                ForEach(envelope.reasons, id: \.self) { reason in
                    Text("⚠ \(reason)").font(.caption2).foregroundStyle(.red)
                }
            } else {
                Text("Collecting…").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .background(levelColor(store.envelope?.level ?? .green).opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(levelColor(store.envelope?.level ?? .green).opacity(0.25), lineWidth: 0.5)
        }
    }

    private func profileCaption(_ vitals: SystemVitals) -> String {
        if vitals.onBattery { return "· battery, cap 2" }
        if !vitals.llmProcNames.isEmpty { return "· AC + LLM, cap 6" }
        return "· AC, cap 10"
    }

    // MARK: Fleet rows

    private func fleetSection(_ title: String, windows: [FleetWindow]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(title.uppercased()) · \(windows.count)")
                .font(.caption2.bold())
                .foregroundStyle(.tertiary)
                .tracking(0.5)
            if windows.isEmpty {
                Text("—").font(.caption).foregroundStyle(.quaternary)
            }
            ForEach(windows) { window in
                FleetRow(window: window, onFocus: { focus(window) }, onReap: { reap(window) })
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 8) {
            if let error = store.lastError {
                Text("⚠ \(error)")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                Button("Reap idle (\(shells.count))") { reapIdle() }
                    .disabled(shells.isEmpty)
                Button("Kill LLM servers") { killLLM() }
                    .disabled(store.snapshot?.vitals.llmProcNames.isEmpty ?? true)
                Spacer()
                Button("Restore fleet…") { showingRestore = true }
            }
            HStack(spacing: 8) {
                Button("Window") {
                    FleetActions.showDockIcon(true)
                    (NSApp.delegate as? AppDelegate)?.showPanel()
                }
                .help("Open as a normal window with a Dock icon — use when the menu bar is full")
                Button("Refresh") { store.refresh() }
                Spacer()
                SettingsLink { Text("Settings…") }
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .font(.caption)
        .buttonStyle(.bordered)
        .controlSize(.small)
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

/// Envelope capsule gauge — fills toward the safe cap for the current power profile.
struct EnvelopeGauge: View {
    let level: EnvelopeLevel
    let fraction: Double

    private var color: Color {
        switch level {
        case .green: return .green
        case .yellow: return .yellow
        case .red: return .red
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color.gradient)
                    .frame(width: max(6, geo.size.width * fraction))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 7)
    }
}

/// One fleet window row — card style.
struct FleetRow: View {
    let window: FleetWindow
    let onFocus: () -> Void
    let onReap: () -> Void

    private var isProtected: Bool { FleetActions.protectedSessions.contains(window.sessionName) }

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
            Text(window.harness.glyph)
                .font(.caption2.bold())
                .frame(minWidth: 26)
                .padding(.vertical, 2)
                .background(dotColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 1) {
                Text(window.windowName)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text(window.paneTitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 1) {
                Text(Format.bytes(window.treeRSSBytes))
                    .font(.caption.monospacedDigit().weight(.medium))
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
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(.white.opacity(0.10), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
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
