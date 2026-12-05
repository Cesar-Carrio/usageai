import Foundation

public struct AntigravityParsedUsage: Sendable, Equatable {
    public let buckets: [QuotaBucket]
    public let notes: [String]
}

public enum AntigravityUsageParser {
    private struct RootPayload: Decodable {
        let status: String?
        let response: String?
        let command: CommandPayload?
    }

    private struct CommandPayload: Decodable {
        let name: String?
        let data: UsageData?
    }

    private struct UsageData: Decodable {
        let description: String?
        let groups: [GroupPayload]?
    }

    private struct GroupPayload: Decodable {
        let name: String
        let description: String?
        let buckets: [BucketPayload]
    }

    private struct BucketPayload: Decodable {
        let id: String
        let name: String
        let description: String?
        let window: String
        let remainingFraction: Double
        let resetTime: String?

        enum CodingKeys: String, CodingKey {
            case id
            case name
            case description
            case window
            case remainingFraction = "remaining_fraction"
            case resetTime = "reset_time"
        }
    }

    public static func parse(jsonData: Data) throws -> AntigravityParsedUsage {
        let decoder = JSONDecoder()
        let root = try decoder.decode(RootPayload.self, from: jsonData)

        if let status = root.status, status.uppercased() != "SUCCESS" {
            throw ParserError.providerFailure(root.response ?? "Antigravity returned status \(status).")
        }

        guard let groups = root.command?.data?.groups else {
            throw ParserError.invalidFormat("Missing quota groups in Antigravity usage output.")
        }

        var buckets: [QuotaBucket] = []
        var notes: [String] = []
        if let desc = root.command?.data?.description, !desc.isEmpty {
            notes.append(desc)
        }

        for group in groups {
            if let groupDesc = group.description, !groupDesc.isEmpty {
                notes.append("\(group.name): \(groupDesc)")
            }

            for rawBucket in group.buckets {
                let resetDate = parseResetDate(rawBucket.resetTime)
                let shortLabel: String
                switch rawBucket.window.lowercased() {
                case "5h":
                    shortLabel = "5-Hour Limit"
                case "weekly":
                    shortLabel = "Weekly Limit"
                default:
                    shortLabel = rawBucket.name
                }

                let resetLabel: String? = resetDate == nil && rawBucket.remainingFraction >= 0.999 ? "Full" : nil
                buckets.append(QuotaBucket(
                    id: "agy-\(rawBucket.id)",
                    groupName: group.name,
                    label: shortLabel,
                    windowLabel: rawBucket.window,
                    remainingFraction: rawBucket.remainingFraction,
                    resetDate: resetDate,
                    resetLabel: resetLabel,
                    detail: rawBucket.description
                ))
            }
        }

        return AntigravityParsedUsage(buckets: buckets, notes: notes)
    }

    public static func parseResetDate(_ isoString: String?) -> Date? {
        guard let isoString, !isoString.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]

        let date = fractional.date(from: isoString) ?? standard.date(from: isoString)
        guard let date else { return nil }
        // Epoch 0 (1970-01-01T00:00:00Z) means the bucket is at 100% and timer hasn't started.
        if date.timeIntervalSince1970 <= 86_400 {
            return nil
        }
        return date
    }
}

public enum ParserError: Error, LocalizedError {
    case invalidFormat(String)
    case providerFailure(String)

    public var errorDescription: String? {
        switch self {
        case .invalidFormat(let msg), .providerFailure(let msg):
            msg
        }
    }
}
