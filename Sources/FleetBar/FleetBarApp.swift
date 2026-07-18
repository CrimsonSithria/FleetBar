import SwiftUI

@main
struct FleetBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = FleetStore.shared

    /// `FleetBar --dump` prints one JSON FleetSnapshot to stdout and exits —
    /// headless verification, and the future phase-2 Supabase publisher seam.
    init() {
        if CommandLine.arguments.contains("--dump") {
            let snapshot = LocalTmuxBackend().collect()
            let envelope = EnvelopeEngine.evaluate(EnvelopeEngine.Inputs(
                agentCount: snapshot.agentCount,
                onBattery: snapshot.vitals.onBattery,
                llmServerCount: snapshot.vitals.llmProcNames.count,
                memFreePct: snapshot.vitals.memFreePct,
                swapUsedBytes: snapshot.vitals.swapUsedBytes
            ))
            struct Dump: Codable { let snapshot: FleetSnapshot; let envelope: EnvelopeStatus }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            if let data = try? encoder.encode(Dump(snapshot: snapshot, envelope: envelope)) {
                print(String(decoding: data, as: UTF8.self))
            }
            exit(0)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            ContentView()
                .environmentObject(store)
        } label: {
            MenuBarLabel()
                .environmentObject(store)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
        }
    }
}

/// Menu bar label: status symbol + agent count + fleet RSS.
/// (Menu bar template rendering ignores color, so the *symbol* carries status.)
struct MenuBarLabel: View {
    @EnvironmentObject var store: FleetStore

    private var symbol: String {
        switch store.envelope?.level {
        case .red: return "flame.fill"
        case .yellow: return "exclamationmark.circle.fill"
        default: return "circle.fill"
        }
    }

    var body: some View {
        // Minimal width: macOS drops wide status items when the bar is full.
        // Dot = envelope state, number = agent count; everything else is in the menu.
        HStack(spacing: 2) {
            Image(systemName: symbol)
            if let snapshot = store.snapshot {
                Text("\(snapshot.agentCount)")
                    .monospacedDigit()
            } else {
                Text("…")
            }
        }
    }
}
