import XCTest
@testable import FleetBar

final class EnvelopeTests: XCTestCase {
    private func inputs(agentCount: Int, onBattery: Bool = false, llm: Int = 0,
                        memFree: Double = 60, swapGB: Double = 0) -> EnvelopeEngine.Inputs {
        EnvelopeEngine.Inputs(
            agentCount: agentCount,
            onBattery: onBattery,
            llmServerCount: llm,
            memFreePct: memFree,
            swapUsedBytes: Int64(swapGB * 1_073_741_824)
        )
    }

    // AC, no local LLM: green ≤8, yellow 9–10, red >10
    func testACNoLLM() {
        XCTAssertEqual(EnvelopeEngine.evaluate(inputs(agentCount: 8)).level, .green)
        XCTAssertEqual(EnvelopeEngine.evaluate(inputs(agentCount: 9)).level, .yellow)
        XCTAssertEqual(EnvelopeEngine.evaluate(inputs(agentCount: 10)).level, .yellow)
        XCTAssertEqual(EnvelopeEngine.evaluate(inputs(agentCount: 11)).level, .red)
        XCTAssertEqual(EnvelopeEngine.evaluate(inputs(agentCount: 5)).maxAgents, 10)
    }

    // AC + local LLM: green ≤4, yellow 5–6, red >6
    func testACWithLLM() {
        XCTAssertEqual(EnvelopeEngine.evaluate(inputs(agentCount: 4, llm: 1)).level, .green)
        XCTAssertEqual(EnvelopeEngine.evaluate(inputs(agentCount: 5, llm: 1)).level, .yellow)
        XCTAssertEqual(EnvelopeEngine.evaluate(inputs(agentCount: 7, llm: 1)).level, .red)
        XCTAssertEqual(EnvelopeEngine.evaluate(inputs(agentCount: 4, llm: 1)).maxAgents, 6)
    }

    // Battery: ≤2 agents AND zero LLM servers; any LLM on battery = red
    func testBattery() {
        XCTAssertEqual(EnvelopeEngine.evaluate(inputs(agentCount: 1, onBattery: true)).level, .green)
        XCTAssertEqual(EnvelopeEngine.evaluate(inputs(agentCount: 2, onBattery: true)).level, .yellow)
        XCTAssertEqual(EnvelopeEngine.evaluate(inputs(agentCount: 3, onBattery: true)).level, .red)
        XCTAssertEqual(EnvelopeEngine.evaluate(inputs(agentCount: 1, onBattery: true, llm: 1)).level, .red)
        XCTAssertEqual(EnvelopeEngine.evaluate(inputs(agentCount: 1, onBattery: true)).maxAgents, 2)
    }

    // System overrides beat headcount
    func testOverrides() {
        let lowMem = EnvelopeEngine.evaluate(inputs(agentCount: 1, memFree: 8))
        XCTAssertEqual(lowMem.level, .red)
        XCTAssertTrue(lowMem.reasons.contains { $0.contains("memory free") })

        let highSwap = EnvelopeEngine.evaluate(inputs(agentCount: 1, swapGB: 5))
        XCTAssertEqual(highSwap.level, .yellow) // stale swap warns; it does not mean danger now
        XCTAssertTrue(highSwap.reasons.contains { $0.contains("swap") })

        // memory-free override still wins red even over a clean headcount
        let lowMemHighSwap = EnvelopeEngine.evaluate(inputs(agentCount: 1, memFree: 8, swapGB: 5))
        XCTAssertEqual(lowMemHighSwap.level, .red)

        let okSwap = EnvelopeEngine.evaluate(inputs(agentCount: 1, swapGB: 3.9))
        XCTAssertEqual(okSwap.level, .green)
    }

    func testReasonsPopulatedOnRed() {
        let status = EnvelopeEngine.evaluate(inputs(agentCount: 12, onBattery: true, llm: 2))
        XCTAssertEqual(status.level, .red)
        XCTAssertGreaterThanOrEqual(status.reasons.count, 2)
    }
}
