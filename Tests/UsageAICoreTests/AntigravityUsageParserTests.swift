import Foundation
import Testing
@testable import UsageAICore

@Suite("AntigravityUsageParser")
struct AntigravityUsageParserTests {
    @Test("Parses live agy usage JSON groups, buckets, and epoch-0 reset")
    func parsesLivePayload() throws {
        let json = """
        {
          "conversation_id": "",
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "description": "Within each group, models share a weekly limit and a 5-hour limit.",
              "groups": [
                {
                  "name": "Gemini Models",
                  "description": "Models within this group: Gemini 4 Neon, Gemini 4 Carbon",
                  "buckets": [
                    {
                      "id": "gemini-weekly",
                      "name": "Weekly Limit Remaining",
                      "description": "You have used some of your weekly limit.",
                      "window": "weekly",
                      "remaining_fraction": 0.8221258521080017,
                      "reset_time": "2026-12-12T01:23:44Z"
                    },
                    {
                      "id": "gemini-5h",
                      "name": "Five Hour Limit Remaining",
                      "window": "5h",
                      "remaining_fraction": 0.8602506518363953,
                      "reset_time": "2026-12-05T22:19:46Z"
                    }
                  ]
                },
                {
                  "name": "Claude and GPT models",
                  "description": "Models within this group: Claude Opus 5.5, Claude Sonnet 5.5",
                  "buckets": [
                    {
                      "id": "3p-weekly",
                      "name": "Weekly Limit Remaining",
                      "window": "weekly",
                      "remaining_fraction": 0.7000356912612915,
                      "reset_time": "2026-12-12T01:53:38Z"
                    },
                    {
                      "id": "3p-5h",
                      "name": "Five Hour Limit Remaining",
                      "window": "5h",
                      "remaining_fraction": 1,
                      "reset_time": "1970-01-01T00:00:00Z"
                    }
                  ]
                }
              ]
            }
          }
        }
        """.data(using: .utf8)!

        let parsed = try AntigravityUsageParser.parse(jsonData: json)
        #expect(parsed.buckets.count == 4)
        #expect(parsed.buckets[0].id == "agy-gemini-weekly")
        #expect(parsed.buckets[0].remainingPercent == 82)
        #expect(parsed.buckets[0].resetDate != nil)
        #expect(parsed.buckets[1].label == "5-Hour Limit")
        #expect(parsed.buckets[2].groupName == "Claude and GPT models")
        #expect(parsed.buckets[3].remainingPercent == 100)
        #expect(parsed.buckets[3].resetDate == nil)
        #expect(parsed.buckets[3].resetLabel == "Full")
    }

    @Test("Throws provider failure when status is non-success")
    func nonSuccessStatus() {
        let json = """
        {"status": "ERROR", "response": "Not signed in"}
        """.data(using: .utf8)!
        #expect(throws: ParserError.self) {
            _ = try AntigravityUsageParser.parse(jsonData: json)
        }
    }
}
