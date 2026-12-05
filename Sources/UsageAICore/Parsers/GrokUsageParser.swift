import Foundation

public struct GrokPTYUsageResult: Sendable, Equatable {
    public let planName: String?
    public let buckets: [QuotaBucket]
    public let notes: [String]
}

public enum GrokUsageParser {
    private struct DaemonUsageEnvelope: Decodable {
        let planName: String?
        let remainingFraction: Double?
        let usedPercentage: Double?
        let resetAt: String?
        let limits: [DaemonLimit]?

        struct DaemonLimit: Decodable {
            let name: String?
            let window: String?
            let remainingFraction: Double?
            let usedPercentage: Double?
            let resetAt: String?
        }
    }

    private struct SignalRecord: Decodable {
        let contextTokensUsed: Int?
        let primaryModelId: String?
    }

    public static func parseDaemonJSON(_ data: Data) -> GrokPTYUsageResult? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let payload = try? decoder.decode(DaemonUsageEnvelope.self, from: data) else {
            return nil
        }

        var buckets: [QuotaBucket] = []
        if let limits = payload.limits, !limits.isEmpty {
            for (idx, item) in limits.enumerated() {
                let remaining: Double
                if let rem = item.remainingFraction {
                    remaining = rem
                } else if let used = item.usedPercentage {
                    remaining = 1.0 - (used / 100.0)
                } else {
                    continue
                }
                let name = item.name ?? "Usage Limit"
                let resetDate = AntigravityUsageParser.parseResetDate(item.resetAt)
                buckets.append(QuotaBucket(
                    id: "grok-daemon-\(idx)",
                    groupName: nil,
                    label: name,
                    windowLabel: item.window ?? "weekly",
                    remainingFraction: remaining,
                    resetDate: resetDate,
                    resetLabel: item.resetAt,
                    detail: nil
                ))
            }
        } else if payload.remainingFraction != nil || payload.usedPercentage != nil {
            let remaining = payload.remainingFraction ?? (1.0 - ((payload.usedPercentage ?? 0) / 100.0))
            let resetDate = AntigravityUsageParser.parseResetDate(payload.resetAt)
            buckets.append(QuotaBucket(
                id: "grok-weekly",
                groupName: nil,
                label: "Weekly Limit",
                windowLabel: "weekly",
                remainingFraction: remaining,
                resetDate: resetDate,
                resetLabel: payload.resetAt,
                detail: nil
            ))
        }

        guard !buckets.isEmpty else { return nil }
        return GrokPTYUsageResult(planName: payload.planName, buckets: buckets, notes: [])
    }

    public static func parsePTYScreen(_ screenText: String, now: Date = Date()) -> GrokPTYUsageResult {
        let lines = screenText
            .components(separatedBy: .newlines)
            .map { cleanBoxLine($0) }
            .filter { !$0.isEmpty }

        var planName: String?
        var buckets: [QuotaBucket] = []
        var notes: [String] = []
        var seenIDs = Set<String>()

        var i = 0
        while i < lines.count {
            let line = lines[i]

            if line.localizedCaseInsensitiveContains("Usage limits are managed by your team") {
                notes.append(line)
            }

            if let match = line.firstMatch(of: /(?i)((?:Weekly|5-hour|Five[- ]hour|Daily|Monthly|Plan)\s+limit)(?:\s*\(([^)]+)\))?/) {
                let rawLabel = String(match.1).capitalized
                if let capturedPlan = match.2 {
                    let trimmedPlan = String(capturedPlan).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmedPlan.isEmpty {
                        planName = trimmedPlan
                    }
                }

                var remainingFraction: Double?
                var resetLabel: String?
                var resetDate: Date?

                let lookaheadLimit = min(lines.count, i + 5)
                var j = i + 1
                while j < lookaheadLimit {
                    let next = lines[j]
                    if remainingFraction == nil,
                       let pctMatch = next.firstMatch(of: /(?i)(\d{1,3}(?:\.\d+)?)\s*%(?:\s*(used|remaining|left))?/) {
                        if let pct = Double(pctMatch.1) {
                            let clamped = min(100.0, max(0.0, pct))
                            let qualifier = pctMatch.2.map { String($0).lowercased() } ?? "used"
                            if qualifier == "remaining" || qualifier == "left" {
                                remainingFraction = clamped / 100.0
                            } else {
                                remainingFraction = 1.0 - (clamped / 100.0)
                            }
                        }
                    } else if resetLabel == nil,
                              let resetMatch = next.firstMatch(of: /(?i)^resets?\s*:?\s*(.+)$/) {
                        let rawReset = String(resetMatch.1).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !rawReset.isEmpty {
                            resetLabel = rawReset
                            resetDate = parseResetDate(rawReset, now: now)
                        }
                    }
                    j += 1
                }

                if let remainingFraction {
                    let window = rawLabel.lowercased().contains("5") || rawLabel.lowercased().contains("five") ? "5h" : "weekly"
                    let id = "grok-\(window)"
                    if !seenIDs.contains(id) {
                        seenIDs.insert(id)
                        buckets.append(QuotaBucket(
                            id: id,
                            groupName: nil,
                            label: rawLabel,
                            windowLabel: window,
                            remainingFraction: remainingFraction,
                            resetDate: resetDate,
                            resetLabel: resetLabel,
                            detail: nil
                        ))
                    }
                }
            }

            i += 1
        }

        return GrokPTYUsageResult(planName: planName, buckets: buckets, notes: notes)
    }

    public static func parseResetDate(_ raw: String, now: Date = Date()) -> Date? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let calendar = Calendar(identifier: .gregorian)
        let currentYear = calendar.component(.year, from: now)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current

        let formatsWithYear = [
            "MMMM d, yyyy HH:mm",
            "MMM d, yyyy HH:mm",
            "MMMM d, yyyy h:mma",
            "MMM d, yyyy h:mma",
            "MMMM d yyyy HH:mm",
            "MMM d yyyy HH:mm"
        ]
        for format in formatsWithYear {
            formatter.dateFormat = format
            if let date = formatter.date(from: cleaned) {
                return date
            }
        }

        let formatsWithoutYear = [
            "MMMM d, HH:mm",
            "MMM d, HH:mm",
            "MMMM d, h:mma",
            "MMM d, h:mma",
            "MMMM d HH:mm",
            "MMM d HH:mm"
        ]
        for format in formatsWithoutYear {
            formatter.dateFormat = format
            if let candidate = formatter.date(from: cleaned) {
                var comps = calendar.dateComponents([.month, .day, .hour, .minute], from: candidate)
                comps.year = currentYear
                if let resolved = calendar.date(from: comps) {
                    if resolved.timeIntervalSince(now) < -86_400 * 7 {
                        comps.year = currentYear + 1
                        return calendar.date(from: comps) ?? resolved
                    }
                    return resolved
                }
            }
        }

        return nil
    }

    public static func aggregateLocalSignals(
        sessionsRoot: URL = CLIResolver.homeDirectory
            .appendingPathComponent(".grok", isDirectory: true)
            .appendingPathComponent("sessions", isDirectory: true),
        withinDays: Int = 7,
        now: Date = Date()
    ) -> LocalSessionStats? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sessionsRoot.path),
              let enumerator = fm.enumerator(
                at: sessionsRoot,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
              ) else {
            return nil
        }

        let cutoff = now.addingTimeInterval(-Double(withinDays) * 86_400)
        var sessionCount = 0
        var totalTokens = 0

        for case let fileURL as URL in enumerator {
            guard fileURL.lastPathComponent == "signals.json" else { continue }
            guard let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                  values.isRegularFile == true,
                  let modified = values.contentModificationDate,
                  modified >= cutoff else {
                continue
            }
            sessionCount += 1
            if let data = try? Data(contentsOf: fileURL),
               let record = try? JSONDecoder().decode(SignalRecord.self, from: data),
               let tokens = record.contextTokensUsed {
                totalTokens += tokens
            }
        }

        guard sessionCount > 0 else { return nil }
        return LocalSessionStats(
            sessionCount: sessionCount,
            totalTokens: totalTokens > 0 ? totalTokens : nil,
            estimatedCostUSD: nil,
            periodLabel: "Last \(withinDays)d"
        )
    }

    private static func cleanBoxLine(_ line: String) -> String {
        let boxChars = CharacterSet(charactersIn: "│┌┐└┘─╭╮╰╯✗ ")
        return line.trimmingCharacters(in: boxChars)
    }
}
