import Foundation

public struct ClaudePTYUsageResult: Sendable, Equatable {
    public let planName: String?
    public let buckets: [QuotaBucket]
    public let notes: [String]
}

public enum ClaudeUsageParser {
    private struct AuthStatusPayload: Decodable {
        let loggedIn: Bool?
        let email: String?
        let orgName: String?
        let subscriptionType: String?
        let planTier: String?
    }

    private struct StatusLineCachePayload: Decodable {
        let capturedAt: Double
        let rateLimits: RateLimits

        enum CodingKeys: String, CodingKey {
            case capturedAt = "captured_at"
            case rateLimits = "rate_limits"
        }

        struct RateLimits: Decodable {
            let fiveHour: Bucket?
            let sevenDay: Bucket?

            enum CodingKeys: String, CodingKey {
                case fiveHour = "five_hour"
                case sevenDay = "seven_day"
            }
        }

        struct Bucket: Decodable {
            let usedPercentage: Double?
            let resetsAt: Double?

            enum CodingKeys: String, CodingKey {
                case usedPercentage = "used_percentage"
                case resetsAt = "resets_at"
            }
        }
    }

    public static func parseAuthStatus(_ data: Data, cliPath: String?, cliVersion: String?) -> ProviderAuthInfo? {
        guard let payload = try? JSONDecoder().decode(AuthStatusPayload.self, from: data) else {
            return nil
        }
        let loggedIn = payload.loggedIn ?? false
        let planName = formatPlanName(planTier: payload.planTier, subscriptionType: payload.subscriptionType)
        return ProviderAuthInfo(
            status: loggedIn ? .connected : .signedOut,
            accountLabel: payload.email ?? payload.orgName,
            planName: planName,
            cliPath: cliPath,
            cliVersion: cliVersion
        )
    }

    public static func formatPlanName(planTier: String?, subscriptionType: String?) -> String? {
        if let tier = planTier?.lowercased() {
            switch tier {
            case "max_20x": return "Max 20x"
            case "max_5x": return "Max 5x"
            case "ultra": return "Ultra"
            case "pro": return "Pro"
            default:
                return tier.replacingOccurrences(of: "_", with: " ").capitalized
            }
        }
        if let sub = subscriptionType, !sub.isEmpty {
            return sub.capitalized
        }
        return nil
    }

    public static func parseStatusLineCache(
        _ data: Data,
        now: Date = Date(),
        maxAgeSeconds: TimeInterval = 300
    ) -> (buckets: [QuotaBucket], capturedAt: Date, isFresh: Bool)? {
        guard let payload = try? JSONDecoder().decode(StatusLineCachePayload.self, from: data) else {
            return nil
        }
        let capturedAt = Date(timeIntervalSince1970: payload.capturedAt)
        let isFresh = now.timeIntervalSince(capturedAt) <= maxAgeSeconds
        var buckets: [QuotaBucket] = []

        if let fiveHour = payload.rateLimits.fiveHour, let used = fiveHour.usedPercentage {
            let resetDate = fiveHour.resetsAt.map { Date(timeIntervalSince1970: $0) }
            buckets.append(QuotaBucket(
                id: "claude-5h",
                groupName: nil,
                label: "5-Hour Session",
                windowLabel: "5h",
                remainingFraction: 1.0 - (used / 100.0),
                resetDate: resetDate,
                resetLabel: nil,
                detail: "Captured from active Claude Code session"
            ))
        }

        if let sevenDay = payload.rateLimits.sevenDay, let used = sevenDay.usedPercentage {
            let resetDate = sevenDay.resetsAt.map { Date(timeIntervalSince1970: $0) }
            buckets.append(QuotaBucket(
                id: "claude-7d",
                groupName: nil,
                label: "Weekly (All Models)",
                windowLabel: "weekly",
                remainingFraction: 1.0 - (used / 100.0),
                resetDate: resetDate,
                resetLabel: nil,
                detail: "Captured from active Claude Code session"
            ))
        }

        guard !buckets.isEmpty else { return nil }
        return (buckets, capturedAt, isFresh)
    }

    public static func parsePTYScreen(_ screenText: String, now: Date = Date()) -> ClaudePTYUsageResult {
        let lines = screenText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var planName: String?
        for line in lines {
            if let match = line.firstMatch(of: /Claude\s+(Ultra|Max(?:\s+20x|\s+5x)?|Pro|Team|Enterprise)/) {
                planName = String(match.1)
                break
            }
        }

        var buckets: [QuotaBucket] = []
        var seenIDs = Set<String>()
        var notes: [String] = []

        var i = 0
        while i < lines.count {
            let line = lines[i]

            if line.localizedCaseInsensitiveContains("Usage credits are") ||
               line.localizedCaseInsensitiveContains("Extra usage") {
                if !notes.contains(line) {
                    notes.append(line)
                }
            }

            if let headerInfo = matchBucketHeader(line) {
                var usedFraction: Double?
                var resetLabel: String?
                var resetDate: Date?

                let lookaheadLimit = min(lines.count, i + 5)
                var j = i + 1
                while j < lookaheadLimit {
                    let next = lines[j]
                    if matchBucketHeader(next) != nil {
                        break
                    }
                    if usedFraction == nil, let pct = parsePercentageLine(next) {
                        usedFraction = pct.usedFraction
                    } else if resetLabel == nil, let rawReset = parseResetLine(next) {
                        resetLabel = rawReset
                        resetDate = parseResetDate(rawReset, now: now)
                    }
                    j += 1
                }

                if let usedFraction {
                    let id = headerInfo.id
                    if !seenIDs.contains(id) {
                        seenIDs.insert(id)
                        buckets.append(QuotaBucket(
                            id: id,
                            groupName: nil,
                            label: headerInfo.label,
                            windowLabel: headerInfo.windowLabel,
                            remainingFraction: 1.0 - usedFraction,
                            resetDate: resetDate,
                            resetLabel: resetLabel,
                            detail: nil
                        ))
                    }
                }
            }

            i += 1
        }

        return ClaudePTYUsageResult(planName: planName, buckets: buckets, notes: notes)
    }

    private struct HeaderMatch {
        let id: String
        let label: String
        let windowLabel: String
    }

    private static func matchBucketHeader(_ line: String) -> HeaderMatch? {
        let lowered = line.lowercased()
        if lowered.hasPrefix("current session") {
            return HeaderMatch(id: "claude-5h", label: "Current Session", windowLabel: "5h")
        }
        if lowered.hasPrefix("current week") {
            // Handle minor TUI truncation like "(ll models)" when a spinner overwrote 'a'
            if let parenRange = line.range(of: #"\(([^)]+)\)"#, options: .regularExpression) {
                let rawInner = String(line[parenRange])
                    .trimmingCharacters(in: CharacterSet(charactersIn: "() "))
                let normalizedInner: String
                if rawInner.lowercased() == "all models" || rawInner.lowercased() == "ll models" {
                    normalizedInner = "All Models"
                } else {
                    normalizedInner = rawInner
                }
                let slug = normalizedInner.lowercased()
                    .replacingOccurrences(of: " ", with: "-")
                    .filter { $0.isLetter || $0.isNumber || $0 == "-" }
                return HeaderMatch(
                    id: "claude-week-\(slug)",
                    label: "Weekly (\(normalizedInner))",
                    windowLabel: "weekly"
                )
            }
            return HeaderMatch(id: "claude-week", label: "Weekly", windowLabel: "weekly")
        }
        return nil
    }

    private static func parsePercentageLine(_ line: String) -> (usedFraction: Double, isRemaining: Bool)? {
        if let match = line.firstMatch(of: /(\d{1,3}(?:\.\d+)?)\s*%\s*(used|left|remaining)?/.ignoresCase()) {
            guard let pct = Double(match.1) else { return nil }
            let qualifier = match.2.map { String($0).lowercased() } ?? "used"
            let clamped = min(100.0, max(0.0, pct))
            if qualifier == "left" || qualifier == "remaining" {
                return (1.0 - clamped / 100.0, true)
            }
            return (clamped / 100.0, false)
        }
        return nil
    }

    private static func parseResetLine(_ line: String) -> String? {
        if let match = line.firstMatch(of: /(?i)^resets?\s*:?\s*(.+)$/) {
            let value = String(match.1).trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        return nil
    }

    public static func parseResetDate(_ raw: String, now: Date = Date()) -> Date? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var timeZone = TimeZone.current

        if let tzMatch = text.firstMatch(of: /\(([^)]+)\)\s*$/) {
            let tzID = String(tzMatch.1).trimmingCharacters(in: .whitespacesAndNewlines)
            if let parsedTZ = TimeZone(identifier: tzID) {
                timeZone = parsedTZ
            }
            text = text[..<tzMatch.range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Normalize "Dec 6 at 11pm" or "Dec 6 at 11:30pm" or "11:30pm"
        let cleaned = text.replacingOccurrences(of: " at ", with: " ")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let currentYear = calendar.component(.year, from: now)
        let dateTimeFormats = [
            "MMM d h:mma yyyy",
            "MMM d ha yyyy",
            "MMMM d h:mma yyyy",
            "MMMM d ha yyyy",
            "MMM d, h:mma yyyy",
            "MMM d, ha yyyy"
        ]

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone

        for format in dateTimeFormats {
            formatter.dateFormat = format
            if let candidate = formatter.date(from: "\(cleaned) \(currentYear)") ??
                formatter.date(from: "\(cleaned.replacingOccurrences(of: ",", with: "")) \(currentYear)") {
                // Handle Dec -> Jan rollover
                if candidate.timeIntervalSince(now) < -86_400 * 7 {
                    if let nextYear = formatter.date(from: "\(cleaned) \(currentYear + 1)") {
                        return nextYear
                    }
                }
                return candidate
            }
        }

        // Time-only like "3:30pm" or "4pm" -> today or tomorrow in that timezone
        let timeOnlyFormats = ["h:mma", "ha", "H:mm"]
        let todayComponents = calendar.dateComponents([.year, .month, .day], from: now)
        for format in timeOnlyFormats {
            formatter.dateFormat = format
            if let parsedTime = formatter.date(from: cleaned) {
                let timeComps = calendar.dateComponents([.hour, .minute], from: parsedTime)
                var combined = DateComponents()
                combined.year = todayComponents.year
                combined.month = todayComponents.month
                combined.day = todayComponents.day
                combined.hour = timeComps.hour
                combined.minute = timeComps.minute
                if let candidate = calendar.date(from: combined) {
                    if candidate < now.addingTimeInterval(-60) {
                        return calendar.date(byAdding: .day, value: 1, to: candidate)
                    }
                    return candidate
                }
            }
        }

        return nil
    }
}
