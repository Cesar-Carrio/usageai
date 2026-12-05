import Foundation
import Testing
@testable import UsageAICore

@Suite("GrokUsageParser")
struct GrokUsageParserTests {
    @Test("Parses Grok PTY /usage modal output")
    func parsesPTYModal() {
        let screen = """
        ┌──────────────────────────────────────────── [✗] ─┐
        │ Context usage Usage limit Session info │
        │──────────────────────────────────────────────────│
        │ Weekly limit (SuperGrok Heavy) │
        │ │
        │ █████████░░░░░░░░░░░░░░░░░░░░░ 29% │
        │ Resets: December 7, 22:32 │
        │ │
        │ Loading session usage… │
        └──────────────────────────────────────────────────┘
        """

        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-05T13:40:00-08:00")!
        let parsed = GrokUsageParser.parsePTYScreen(screen, now: fixedNow)

        #expect(parsed.planName == "SuperGrok Heavy")
        #expect(parsed.buckets.count == 1)
        #expect(parsed.buckets[0].label == "Weekly Limit")
        #expect(parsed.buckets[0].usedPercent == 29)
        #expect(parsed.buckets[0].remainingPercent == 71)
        #expect(parsed.buckets[0].resetLabel == "December 7, 22:32")
        #expect(parsed.buckets[0].resetDate != nil)
    }

    @Test("Aggregates local Grok signals.json files")
    func aggregatesLocalSignals() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("grok-signals-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let sessionDir = tempRoot.appendingPathComponent("proj/sess1", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionDir, withIntermediateDirectories: true)
        let signals = #"{"contextTokensUsed": 1937, "primaryModelId": "grok-4.7"}"#.data(using: .utf8)!
        try signals.write(to: sessionDir.appendingPathComponent("signals.json"))

        let stats = GrokUsageParser.aggregateLocalSignals(sessionsRoot: tempRoot, withinDays: 7)
        #expect(stats?.sessionCount == 1)
        #expect(stats?.totalTokens == 1937)
    }
}
