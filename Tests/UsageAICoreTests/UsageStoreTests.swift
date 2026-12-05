import Foundation
import Testing
@testable import UsageAICore

@Suite("UsageStore and ClaudeStatusHookManager")
struct UsageStoreTests {
    @Test("Computes lowest remaining badge and all-providers badge")
    @MainActor
    func menuBarBadgeFormatting() {
        let suiteName = "UsageStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = UsageStore(providers: [], userDefaults: defaults)
        store.setSnapshot(ProviderSnapshot(
            provider: .antigravity,
            auth: ProviderAuthInfo(status: .connected),
            buckets: [QuotaBucket(id: "agy-1", label: "Weekly", windowLabel: "weekly", remainingFraction: 0.70)],
            source: .liveCLI,
            fetchedAt: Date()
        ))
        store.setSnapshot(ProviderSnapshot(
            provider: .claude,
            auth: ProviderAuthInfo(status: .connected),
            buckets: [QuotaBucket(id: "cl-1", label: "Session", windowLabel: "5h", remainingFraction: 0.80)],
            source: .ptySnapshot,
            fetchedAt: Date()
        ))
        store.setSnapshot(ProviderSnapshot(
            provider: .grok,
            auth: ProviderAuthInfo(status: .connected),
            buckets: [QuotaBucket(id: "grk-1", label: "Weekly", windowLabel: "weekly", remainingFraction: 0.25)],
            source: .ptySnapshot,
            fetchedAt: Date()
        ))

        #expect(store.menuBarBadgeText == "25%")
        #expect(store.menuBarSeverity == .warning)
        #expect(store.hoverSummaryText == """
        UsageAI
        Antigravity: 70% left
        Claude: 80% left
        Grok Build: 25% left
        """)

        store.settings.menuBarStyle = .allProviders
        #expect(store.menuBarBadgeText == "AGY 70% · CL 80% · GRK 25%")

        store.settings.displayMode = .used
        #expect(store.menuBarBadgeText == "AGY 30% · CL 20% · GRK 75%")
        #expect(store.hoverSummaryText == """
        UsageAI
        Antigravity: 30% used
        Claude: 20% used
        Grok Build: 75% used
        """)

        store.settings.menuBarStyle = .iconOnly
        #expect(store.menuBarBadgeText.isEmpty)
    }

    @Test("ClaudeStatusHookManager installs and restores existing statusLine safely")
    func claudeHookInstallUninstall() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("claude-hook-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let settingsURL = tempDir.appendingPathComponent("settings.json")
        let appSupportURL = tempDir.appendingPathComponent("AppSupport", isDirectory: true)

        let initialSettings = """
        {
          "theme": "auto",
          "statusLine": {
            "command": "echo existing",
            "type": "command"
          }
        }
        """
        try initialSettings.write(to: settingsURL, atomically: true, encoding: .utf8)

        let manager = ClaudeStatusHookManager(settingsURL: settingsURL, appSupportURL: appSupportURL)
        #expect(manager.isInstalled() == false)

        try manager.install()
        #expect(manager.isInstalled() == true)

        let script = try String(contentsOf: manager.hookScriptURL, encoding: .utf8)
        #expect(script.contains("echo existing"))
        #expect(script.contains("3<<<\"$INPUT\""))

        try manager.uninstall()
        #expect(manager.isInstalled() == false)

        let restoredData = try Data(contentsOf: settingsURL)
        let restoredJSON = try JSONSerialization.jsonObject(with: restoredData) as! [String: Any]
        #expect(restoredJSON["theme"] as? String == "auto")
        let statusLine = restoredJSON["statusLine"] as? [String: Any]
        #expect(statusLine?["command"] as? String == "echo existing")
    }
}
