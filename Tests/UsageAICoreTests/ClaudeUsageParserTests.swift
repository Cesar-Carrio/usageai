import Foundation
import Testing
@testable import UsageAICore

@Suite("ClaudeUsageParser")
struct ClaudeUsageParserTests {
    @Test("Parses claude auth status JSON")
    func parsesAuthStatus() {
        let json = """
        {
          "loggedIn": true,
          "email": "dev@example.com",
          "orgName": "Dev Org",
          "subscriptionType": "max",
          "planTier": "max_20x"
        }
        """.data(using: .utf8)!

        let auth = ClaudeUsageParser.parseAuthStatus(json, cliPath: "/usr/local/bin/claude", cliVersion: "2.1.337")
        #expect(auth?.status == .connected)
        #expect(auth?.accountLabel == "dev@example.com")
        #expect(auth?.planName == "Max 20x")
    }

    @Test("Parses statusLine hook cache JSON")
    func parsesStatusLineCache() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let json = """
        {
          "captured_at": 1799999900,
          "rate_limits": {
            "five_hour": { "used_percentage": 23.5, "resets_at": 1800003600 },
            "seven_day": { "used_percentage": 41.2, "resets_at": 1800500000 }
          }
        }
        """.data(using: .utf8)!

        let parsed = ClaudeUsageParser.parseStatusLineCache(json, now: now, maxAgeSeconds: 300)
        #expect(parsed != nil)
        #expect(parsed?.isFresh == true)
        #expect(parsed?.buckets.count == 2)
        #expect(parsed?.buckets[0].usedPercent == 24)
        #expect(parsed?.buckets[0].remainingPercent == 77)
        #expect(parsed?.buckets[1].usedPercent == 41)
    }

    @Test("Parses Claude PTY /usage screen output")
    func parsesPTYScreen() {
        let screen = """
        Opus 5.5 · Claude Ultra
        Settings Status Config Usage Stats
        Current session
        ██████████                                        20% used
        Resets 5:30pm (America/Los_Angeles)
        Current week (ll models)
        ██████████████████████████████████████████████████100%used
        Resets Dec 6 at 11pm (America/Los_Angeles)
        Current week (Fable)
        ████████████████████████████████████████▌ 81%used
        Resets Dec 6 at 11pm (America/Los_Angeles)
        Usage credits are off · /usage-credits to turn them on
        """

        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-05T13:40:00-08:00")!
        let parsed = ClaudeUsageParser.parsePTYScreen(screen, now: fixedNow)

        #expect(parsed.planName == "Ultra")
        #expect(parsed.buckets.count == 3)
        #expect(parsed.buckets[0].id == "claude-5h")
        #expect(parsed.buckets[0].usedPercent == 20)
        #expect(parsed.buckets[0].remainingPercent == 80)
        #expect(parsed.buckets[0].resetDate != nil)

        #expect(parsed.buckets[1].label == "Weekly (All Models)")
        #expect(parsed.buckets[1].usedPercent == 100)
        #expect(parsed.buckets[1].remainingPercent == 0)
        #expect(parsed.buckets[1].resetDate != nil)

        #expect(parsed.buckets[2].label == "Weekly (Fable)")
        #expect(parsed.buckets[2].usedPercent == 81)
        #expect(parsed.buckets[2].remainingPercent == 19)
        #expect(parsed.notes.contains("Usage credits are off · /usage-credits to turn them on"))
    }
}
