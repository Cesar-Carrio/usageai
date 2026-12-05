import Foundation
import Observation

public protocol QuotaNotifier: Sendable {
    func notifyLowQuota(provider: AIProviderID, bucket: QuotaBucket, remainingPercent: Int) async
}

@MainActor
@Observable
public final class UsageStore {
    public private(set) var antigravity: ProviderSnapshot
    public private(set) var claude: ProviderSnapshot
    public private(set) var grok: ProviderSnapshot

    public private(set) var isRefreshing: Bool = false
    public private(set) var refreshingProviders: Set<AIProviderID> = []
    public private(set) var activeLoginProvider: AIProviderID? = nil
    public private(set) var loginStatusMessage: String? = nil
    public private(set) var claudeHookInstalled: Bool = false
    public private(set) var hookErrorMessage: String? = nil

    // Cached summaries to avoid transitive observation dependencies in views.
    public private(set) var menuBarBadgeText: String = "—"
    public private(set) var menuBarSeverity: QuotaSeverity = .unknown
    public private(set) var hoverSummaryText: String = "UsageAI"
    public private(set) var needsAnySignIn: Bool = false
    public private(set) var lastUpdatedAt: Date? = nil

    public var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            saveSettings()
            recomputeSummaries()
            if oldValue.refreshIntervalMinutes != settings.refreshIntervalMinutes {
                rescheduleAutoRefresh()
            }
        }
    }

    private let providers: [AIProviderID: any UsageProvider]
    private let hookManager: ClaudeStatusHookManager
    private let userDefaults: UserDefaults
    private let settingsKey = "com.usageai.settings.v1"
    private let notifier: (any QuotaNotifier)?
    private let terminalOpener: (@Sendable (String, [String]) -> Bool)?

    private var autoRefreshTask: Task<Void, Never>?
    private var loginTask: Task<Void, Never>?
    private var notifiedBucketKeys: Set<String> = []

    public init(
        providers: [any UsageProvider] = [
            AntigravityProvider(),
            ClaudeProvider(),
            GrokProvider()
        ],
        hookManager: ClaudeStatusHookManager = ClaudeStatusHookManager(),
        userDefaults: UserDefaults = .standard,
        notifier: (any QuotaNotifier)? = nil,
        terminalOpener: (@Sendable (String, [String]) -> Bool)? = nil
    ) {
        var map: [AIProviderID: any UsageProvider] = [:]
        for p in providers {
            map[p.id] = p
        }
        self.providers = map
        self.hookManager = hookManager
        self.userDefaults = userDefaults
        self.notifier = notifier
        self.terminalOpener = terminalOpener

        self.antigravity = .initial(for: .antigravity)
        self.claude = .initial(for: .claude)
        self.grok = .initial(for: .grok)

        if let data = userDefaults.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = AppSettings()
        }

        self.claudeHookInstalled = hookManager.isInstalled()
        recomputeSummaries()
    }

    public func snapshot(for id: AIProviderID) -> ProviderSnapshot {
        switch id {
        case .antigravity: antigravity
        case .claude: claude
        case .grok: grok
        }
    }

    public func setSnapshot(_ snapshot: ProviderSnapshot) {
        switch snapshot.provider {
        case .antigravity: antigravity = snapshot
        case .claude: claude = snapshot
        case .grok: grok = snapshot
        }
        recomputeSummaries()
    }

    public func startAutoRefresh() {
        rescheduleAutoRefresh()
        if lastUpdatedAt == nil {
            Task { [weak self] in
                await self?.refreshAll(forceLive: false)
            }
        }
    }

    public func stopAutoRefresh() {
        autoRefreshTask?.cancel()
        autoRefreshTask = nil
    }

    public func refreshAll(forceLive: Bool = false) async {
        let enabled = settings.enabledProviders
        guard !enabled.isEmpty else { return }

        isRefreshing = true
        refreshingProviders.formUnion(enabled)

        await withTaskGroup(of: ProviderSnapshot.self) { group in
            for providerID in enabled {
                guard let provider = providers[providerID] else { continue }
                let customPath = settings.customPath(for: providerID)
                group.addTask {
                    await provider.fetch(customCLIPath: customPath, forceLive: forceLive)
                }
            }

            for await result in group {
                applySnapshot(result)
                refreshingProviders.remove(result.provider)
            }
        }

        isRefreshing = false
        recomputeSummaries()
    }

    public func refresh(provider providerID: AIProviderID, forceLive: Bool = true) async {
        guard let provider = providers[providerID] else { return }
        refreshingProviders.insert(providerID)
        let customPath = settings.customPath(for: providerID)
        let result = await provider.fetch(customCLIPath: customPath, forceLive: forceLive)
        applySnapshot(result)
        refreshingProviders.remove(providerID)
        recomputeSummaries()
    }

    public func setProviderEnabled(_ providerID: AIProviderID, enabled: Bool) {
        var list = settings.enabledProviders
        if enabled {
            if !list.contains(providerID) {
                list.append(providerID)
            }
        } else {
            list.removeAll { $0 == providerID }
        }
        // Maintain canonical order
        settings.enabledProviders = AIProviderID.allCases.filter { list.contains($0) }
    }

    public func setCustomCLIPath(_ path: String, for providerID: AIProviderID) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            settings.customCLIPaths.removeValue(forKey: providerID.rawValue)
        } else {
            settings.customCLIPaths[providerID.rawValue] = trimmed
        }
    }

    public func toggleClaudeStatusHook(_ enabled: Bool) {
        hookErrorMessage = nil
        do {
            if enabled {
                try hookManager.install()
            } else {
                try hookManager.uninstall()
            }
            claudeHookInstalled = hookManager.isInstalled()
            settings.claudeStatusHookEnabled = claudeHookInstalled
        } catch {
            hookErrorMessage = error.localizedDescription
            claudeHookInstalled = hookManager.isInstalled()
        }
    }

    public func upgradeClaudeStatusHookIfInstalled() {
        guard hookManager.isInstalled() else { return }
        try? hookManager.install()
        claudeHookInstalled = hookManager.isInstalled()
    }

    public func beginSignIn(for providerID: AIProviderID, openInTerminal: Bool = false) {
        loginTask?.cancel()
        activeLoginProvider = providerID

        guard let executable = CLIResolver.resolve(providerID.cliName, customPath: settings.customPath(for: providerID)) else {
            loginStatusMessage = "\(providerID.displayName) CLI (\(providerID.cliName)) not found. Install it or set a custom path below."
            activeLoginProvider = nil
            return
        }

        let args: [String] = switch providerID {
        case .claude: ["auth", "login", "--claudeai"]
        case .grok: ["login", "--oauth"]
        case .antigravity: []
        }

        if providerID == .antigravity || openInTerminal {
            let displayCommand = ([Self.shellSingleQuoted(executable)] + args).joined(separator: " ")
            if let opener = terminalOpener, opener(executable, args) {
                loginStatusMessage = "Opened Terminal for \(providerID.displayName). Finish signing in there, then click Verify."
            } else {
                loginStatusMessage = "Run `\(displayCommand)` in Terminal, then click Verify."
            }
            return
        }

        loginStatusMessage = "Opening \(providerID.displayName) sign-in in your browser…"

        loginTask = Task { [weak self] in
            do {
                let result = try await ProcessRunner.run(
                    executable: executable,
                    arguments: args,
                    timeoutSeconds: 180
                )
                guard let self, !Task.isCancelled else { return }
                if result.exitCode == 0 {
                    self.loginStatusMessage = "\(providerID.displayName) signed in! Fetching usage…"
                    await self.refresh(provider: providerID, forceLive: true)
                    self.activeLoginProvider = nil
                    self.loginStatusMessage = nil
                } else {
                    let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.loginStatusMessage = detail.isEmpty
                        ? "\(providerID.displayName) sign-in exited with code \(result.exitCode). Try 'Sign In in Terminal'."
                        : detail
                    self.activeLoginProvider = nil
                }
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.loginStatusMessage = "Sign-in failed: \(error.localizedDescription)"
                self.activeLoginProvider = nil
            }
        }
    }

    public func dismissLoginBanner() {
        loginTask?.cancel()
        loginTask = nil
        activeLoginProvider = nil
        loginStatusMessage = nil
    }

    // MARK: - Helpers

    private func applySnapshot(_ snapshot: ProviderSnapshot) {
        switch snapshot.provider {
        case .antigravity: antigravity = snapshot
        case .claude: claude = snapshot
        case .grok: grok = snapshot
        }
        evaluateNotifications(for: snapshot)
    }

    private func evaluateNotifications(for snapshot: ProviderSnapshot) {
        guard settings.notificationsEnabled, let notifier else { return }
        let threshold = settings.lowQuotaThresholdPercent

        for bucket in snapshot.buckets {
            let resetKey = bucket.resetDate.map { String(Int($0.timeIntervalSince1970)) } ?? (bucket.resetLabel ?? "none")
            let key = "\(snapshot.provider.rawValue):\(bucket.id):\(resetKey)"
            if bucket.remainingPercent <= threshold {
                if !notifiedBucketKeys.contains(key) {
                    notifiedBucketKeys.insert(key)
                    let pct = bucket.remainingPercent
                    Task {
                        await notifier.notifyLowQuota(
                            provider: snapshot.provider,
                            bucket: bucket,
                            remainingPercent: pct
                        )
                    }
                }
            } else {
                notifiedBucketKeys.remove(key)
            }
        }
    }

    public func recomputeSummaries() {
        let enabledSnapshots = settings.enabledProviders.map { snapshot(for: $0) }
        needsAnySignIn = enabledSnapshots.contains { $0.auth.status == .signedOut || $0.auth.status == .cliMissing }
        lastUpdatedAt = enabledSnapshots.compactMap(\.fetchedAt).max()

        let lowestFraction = enabledSnapshots.compactMap(\.lowestRemainingFraction).min()
        menuBarSeverity = QuotaSeverity.from(remainingFraction: lowestFraction)

        switch settings.menuBarStyle {
        case .iconOnly:
            menuBarBadgeText = ""
        case .lowestPercent:
            if let lowestFraction {
                let pct = settings.displayMode == .remaining
                    ? Int((lowestFraction * 100.0).rounded())
                    : Int(((1.0 - lowestFraction) * 100.0).rounded())
                menuBarBadgeText = "\(pct)%"
            } else {
                menuBarBadgeText = "—"
            }
        case .allProviders:
            let parts = settings.enabledProviders.map { id -> String in
                let snap = snapshot(for: id)
                if let rem = snap.lowestRemainingFraction {
                    let pct = settings.displayMode == .remaining
                        ? Int((rem * 100.0).rounded())
                        : Int(((1.0 - rem) * 100.0).rounded())
                    return "\(id.shortCode) \(pct)%"
                }
                return "\(id.shortCode) —"
            }
            menuBarBadgeText = parts.joined(separator: " · ")
        }

        var hoverLines = ["UsageAI"]
        for id in settings.enabledProviders {
            let snap = snapshot(for: id)
            if let rem = snap.lowestRemainingFraction {
                let pct = settings.displayMode == .remaining
                    ? Int((rem * 100.0).rounded())
                    : Int(((1.0 - rem) * 100.0).rounded())
                let suffix = settings.displayMode == .remaining ? "left" : "used"
                hoverLines.append("\(id.displayName): \(pct)% \(suffix)")
            } else if snap.auth.status == .signedOut || snap.auth.status == .cliMissing {
                hoverLines.append("\(id.displayName): Not signed in")
            } else {
                hoverLines.append("\(id.displayName): Loading…")
            }
        }
        hoverSummaryText = hoverLines.joined(separator: "\n")
    }

    private func rescheduleAutoRefresh() {
        autoRefreshTask?.cancel()
        autoRefreshTask = nil

        let minutes = settings.refreshIntervalMinutes
        guard minutes > 0 else { return }

        autoRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(minutes * 60))
                guard !Task.isCancelled, let self else { break }
                await self.refreshAll(forceLive: false)
            }
        }
    }

    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            userDefaults.set(data, forKey: settingsKey)
        }
    }

    private static func shellSingleQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }
}
