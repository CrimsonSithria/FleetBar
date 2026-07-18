import SwiftUI

/// Sheet listing resumable sessions from disk (last 24h), with staggered respawn.
struct RestoreView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [RestorableSession] = []
    @State private var selected: Set<RestorableSession.ID> = []
    @State private var spawning = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Restore fleet").font(.headline)
            Text("Sessions active in the last 24h. Spawned staggered (3s apart) into the `fleet` tmux session.")
                .font(.caption)
                .foregroundStyle(.secondary)

            List(candidates, selection: $selected) { session in
                HStack {
                    Text(session.kind.rawValue)
                        .font(.caption2.bold())
                        .frame(width: 46, alignment: .leading)
                    VStack(alignment: .leading) {
                        Text(session.label).font(.caption.bold())
                        Text(session.cwd).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(session.lastActivity, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .tag(session.id)
            }
            .frame(minHeight: 220)

            HStack {
                Button("Refresh") { rescan() }
                Spacer()
                Button("Cancel") { dismiss() }
                Button(spawning ? "Spawning…" : "Restore \(selected.count)") { spawn() }
                    .disabled(selected.isEmpty || spawning)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 480)
        .onAppear { rescan() }
    }

    private func rescan() {
        Task.detached {
            let found = RestoreScanner.scan()
            await MainActor.run { candidates = found.sorted { $0.lastActivity > $1.lastActivity } }
        }
    }

    private func spawn() {
        let chosen = candidates.filter { selected.contains($0.id) }
        spawning = true
        Task.detached {
            RestoreSpawner.spawn(chosen)
            await MainActor.run {
                spawning = false
                dismiss()
            }
        }
    }
}
