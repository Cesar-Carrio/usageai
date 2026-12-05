import Foundation
import SwiftUI
import UsageAICore

extension QuotaSeverity {
    var color: Color {
        switch self {
        case .healthy: .green
        case .warning: .orange
        case .critical: .red
        case .unknown: .secondary
        }
    }
}

extension AIProviderID {
    var accentColor: Color {
        switch self {
        case .antigravity: .blue
        case .claude: Color(red: 0.85, green: 0.46, blue: 0.33)
        case .grok: .secondary
        }
    }
}

enum UsageFormatting {
    static func resetSummary(date: Date?, label: String?, now: Date = Date()) -> String? {
        if let date {
            let interval = date.timeIntervalSince(now)
            if interval <= 0 {
                return "Resetting soon"
            }
            let totalMinutes = Int(interval / 60)
            let days = totalMinutes / (60 * 24)
            let hours = (totalMinutes % (60 * 24)) / 60
            let mins = totalMinutes % 60

            if days > 0 {
                return "Resets in \(days)d \(hours)h"
            }
            if hours > 0 {
                return "Resets in \(hours)h \(mins)m"
            }
            return "Resets in \(max(1, mins))m"
        }

        if let label, !label.isEmpty {
            if label == "Full" {
                return "Full quota"
            }
            return "Resets \(label)"
        }
        return nil
    }

    static func relativeUpdated(_ date: Date?) -> String {
        guard let date else { return "Never updated" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return "Updated \(formatter.localizedString(for: date, relativeTo: Date()))"
    }
}
