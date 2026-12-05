import Foundation
import UsageAICore
import UserNotifications

final class NotificationManager: QuotaNotifier, @unchecked Sendable {
    private let isAppBundle: Bool

    init() {
        self.isAppBundle = Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    func requestAuthorizationIfNeeded() {
        guard isAppBundle else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func notifyLowQuota(provider: AIProviderID, bucket: QuotaBucket, remainingPercent: Int) async {
        guard isAppBundle else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }

        let content = UNMutableNotificationContent()
        content.title = "\(provider.displayName) Quota Low (\(remainingPercent)% left)"
        if let resetDate = bucket.resetDate {
            let relative = RelativeDateTimeFormatter()
            relative.unitsStyle = .abbreviated
            let when = relative.localizedString(for: resetDate, relativeTo: Date())
            content.body = "\(bucket.label) is down to \(remainingPercent)% remaining. Resets \(when)."
        } else if let label = bucket.resetLabel {
            content.body = "\(bucket.label) is down to \(remainingPercent)% remaining. Resets: \(label)."
        } else {
            content.body = "\(bucket.label) is down to \(remainingPercent)% remaining."
        }
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "usageai-\(provider.rawValue)-\(bucket.id)",
            content: content,
            trigger: nil
        )
        try? await center.add(request)
    }
}
