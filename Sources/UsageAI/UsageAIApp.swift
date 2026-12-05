import AppKit
import Foundation
import UsageAICore

@main
enum UsageAIEntryPoint {
    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--probe") {
            let redact = CommandLine.arguments.contains("--redact")
            final class SignalBox: @unchecked Sendable {
                let semaphore = DispatchSemaphore(value: 0)
            }
            let box = SignalBox()
            Task.detached {
                await ProbeCLI.run(redact: redact)
                box.semaphore.signal()
            }
            box.semaphore.wait()
            return
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = UsageAIAppDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class UsageAIAppDelegate: NSObject, NSApplicationDelegate {
    private var store: UsageStore?
    private var navigation: AppNavigationModel?
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let notifier = NotificationManager()
        notifier.requestAuthorizationIfNeeded()

        let store = UsageStore(
            notifier: notifier,
            terminalOpener: { executable, arguments in
                TerminalLauncher.openAndRun(executable: executable, arguments: arguments)
            }
        )
        let navigation = AppNavigationModel()
        let controller = StatusBarController(store: store, navigation: navigation)

        self.store = store
        self.navigation = navigation
        self.statusBarController = controller

        store.upgradeClaudeStatusHookIfInstalled()
        store.startAutoRefresh()
    }
}

enum ProbeCLI {
    static func run(redact: Bool = false) async {
        let providers: [any UsageProvider] = [
            AntigravityProvider(),
            ClaudeProvider(),
            GrokProvider()
        ]

        var snapshots: [ProviderSnapshot] = []
        await withTaskGroup(of: ProviderSnapshot.self) { group in
            for provider in providers {
                group.addTask {
                    await provider.fetch(customCLIPath: nil, forceLive: true)
                }
            }
            for await snap in group {
                snapshots.append(snap)
            }
        }

        let order = AIProviderID.allCases
        snapshots.sort {
            (order.firstIndex(of: $0.provider) ?? 0) < (order.firstIndex(of: $1.provider) ?? 0)
        }

        let homePath = CLIResolver.homeDirectory.path
        for snap in snapshots {
            let account = redact ? redactAccount(snap.auth.accountLabel) : (snap.auth.accountLabel ?? "-")
            let cliPathRaw = snap.auth.cliPath ?? "-"
            let cliPath = redact ? cliPathRaw.replacingOccurrences(of: homePath, with: "~") : cliPathRaw

            print("=== \(snap.provider.displayName) (\(snap.provider.vendorSubtitle)) ===")
            print("  Auth: \(snap.auth.status.rawValue) | Account: \(account) | Plan: \(snap.auth.planName ?? "-")")
            print("  Source: \(snap.source.rawValue) | CLI: \(cliPath) (\(snap.auth.cliVersion ?? "-"))")
            if let err = snap.errorMessage {
                let safeErr = redact ? err.replacingOccurrences(of: homePath, with: "~") : err
                print("  Error: \(safeErr)")
            }
            for bucket in snap.buckets {
                let groupPrefix = bucket.groupName.map { "\($0) · " } ?? ""
                let reset = UsageFormatting.resetSummary(date: bucket.resetDate, label: bucket.resetLabel) ?? "No reset info"
                print("  - \(groupPrefix)\(bucket.label): \(bucket.remainingPercent)% remaining (\(bucket.usedPercent)% used) | \(reset)")
            }
            if let stats = snap.localStats {
                print("  Local (\(stats.periodLabel)): \(stats.sessionCount) sessions")
            }
            for note in snap.notes {
                print("  Note: \(note)")
            }
        }
    }

    private static func redactAccount(_ label: String?) -> String {
        guard let label, !label.isEmpty else { return "-" }
        if let atIdx = label.firstIndex(of: "@") {
            let local = String(label[..<atIdx])
            let domain = String(label[label.index(after: atIdx)...])
            let prefix = local.prefix(1)
            let tld = domain.split(separator: ".").last.map(String.init) ?? "***"
            return "\(prefix)***@***.\(tld)"
        }
        return "<redacted>"
    }
}
