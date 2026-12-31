import Foundation

/// Safe-capacity rules verified from the 2026-07-17 Jetsam OOM crash:
///   AC, no local LLM  → green ≤8, yellow 9–10, red >10 agents
///   AC + local LLM    → green ≤4, yellow 5–6,  red >6
///   Battery           → green ≤1, yellow 2 (zero local LLM servers); >2 or any LLM on battery = red
///   Override to red   → memory free <10% | Warning (yellow) → swap used >4 GB
enum EnvelopeEngine {
    struct Inputs: Sendable {
        var agentCount: Int
        var onBattery: Bool
        var llmServerCount: Int
        var memFreePct: Double
        var swapUsedBytes: Int64
    }

    static let swapRedBytes: Int64 = 4 * 1_073_741_824
    static let memFreeRedPct = 10.0

    static func evaluate(_ i: Inputs) -> EnvelopeStatus {
        var level: EnvelopeLevel = .green
        var reasons: [String] = []
        let maxAgents: Int

        if i.onBattery {
            maxAgents = 2
            if i.llmServerCount > 0 {
                level = .red
                reasons.append("\(i.llmServerCount) local LLM server(s) on battery")
            }
            if i.agentCount > 2 { level = .red; reasons.append("\(i.agentCount) agents > 2 on battery") }
            else if i.agentCount == 2 && level < .yellow { level = .yellow }
        } else if i.llmServerCount > 0 {
            maxAgents = 6
            if i.agentCount > 6 { level = max(level, .red); reasons.append("\(i.agentCount) agents > 6 with local LLM") }
            else if i.agentCount > 4 { level = max(level, .yellow) }
        } else {
            maxAgents = 10
            if i.agentCount > 10 { level = max(level, .red); reasons.append("\(i.agentCount) agents > 10") }
            else if i.agentCount > 8 { level = max(level, .yellow) }
        }

        // Hard system overrides — the machine's actual state beats headcount.
        // memory free <10% is the pre-Jetsam signal → red. Swap >4 GB means the
        // machine recently stormed, but macOS leaves stale swap allocated for
        // days → yellow (red here trained alert fatigue within an hour of v1).
        if i.memFreePct < memFreeRedPct {
            level = .red
            reasons.append(String(format: "memory free %.0f%% < %.0f%%", i.memFreePct, memFreeRedPct))
        }
        if i.swapUsedBytes > swapRedBytes {
            level = max(level, .yellow)
            reasons.append("swap \(Format.bytes(i.swapUsedBytes)) > \(Format.bytes(swapRedBytes))")
        }
        return EnvelopeStatus(level: level, agentCount: i.agentCount, maxAgents: maxAgents, reasons: reasons)
    }
}
