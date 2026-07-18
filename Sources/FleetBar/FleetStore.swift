import Foundation
import SwiftUI

/// Main-actor store: polls the backend off-thread, publishes the snapshot.
@MainActor
final class FleetStore: ObservableObject {
    /// Single shared instance (menu bar scene and Dock-mode window both use it).
    static let shared = FleetStore()

    @Published var snapshot: FleetSnapshot?
    @Published var envelope: EnvelopeStatus?
    @Published var lastError: String?

    private let backend: any FleetBackend
    private var timer: Timer?

    var refreshInterval: TimeInterval = 4 {
        didSet { startPolling() }
    }

    init(backend: any FleetBackend = LocalTmuxBackend()) {
        self.backend = backend
    }

    func startPolling() {
        timer?.invalidate()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        let backend = self.backend
        Task.detached {
            let snapshot = backend.collect()
            let envelope = EnvelopeEngine.evaluate(EnvelopeEngine.Inputs(
                agentCount: snapshot.agentCount,
                onBattery: snapshot.vitals.onBattery,
                llmServerCount: snapshot.vitals.llmProcNames.count,
                memFreePct: snapshot.vitals.memFreePct,
                swapUsedBytes: snapshot.vitals.swapUsedBytes
            ))
            await MainActor.run {
                self.snapshot = snapshot
                self.envelope = envelope
                self.lastError = snapshot.collectorError
            }
        }
    }
}
