import Foundation

public struct ClaudeProvider: UsageProvider {
    public let id: AIProviderID = .claude

    private let hookManager: ClaudeStatusHookManager

    public init(hookManager: ClaudeStatusHookManager = ClaudeStatusHookManager()) {
        self.hookManager = hookManager
    }

    public func fetch(customCLIPath: String?, forceLive: Bool) async -> ProviderSnapshot {
        guard let executable = CLIResolver.resolve(id.cliName, customPath: customCLIPath) else {
            return ProviderSnapshot(
                provider: id,
                auth: ProviderAuthInfo(status: .cliMissing),
                source: .unavailable,
                fetchedAt: Date(),
                errorMessage: "Claude CLI (claude) was not found. Install Claude Code or set its path in Accounts."
            )
        }

        async let versionTask = ProviderHelpers.fetchCLIVersion(executable: executable)
        let authStatusResult = try? await ProcessRunner.run(
            executable: executable,
            arguments: ["auth", "status"],
            timeoutSeconds: 8.0
        )
        let cliVersion = await versionTask

        var authInfo = ProviderAuthInfo(status: .unknown, cliPath: executable, cliVersion: cliVersion)
        if let data = authStatusResult?.stdout.data(using: .utf8),
           let parsedAuth = ClaudeUsageParser.parseAuthStatus(data, cliPath: executable, cliVersion: cliVersion) {
            authInfo = parsedAuth
        }

        if authInfo.status == .signedOut {
            return ProviderSnapshot(
                provider: id,
                auth: authInfo,
                source: .unavailable,
                fetchedAt: Date(),
                errorMessage: "Sign in to Claude in Accounts to view usage."
            )
        }

        let localStats = collectLocalSessionStats()

        // Layer 1: Check official statusLine hook cache first when not forcing live PTY.
        let cachedHook = readHookCache()
        if !forceLive, let cachedHook, cachedHook.isFresh {
            return ProviderSnapshot(
                provider: id,
                auth: authInfo,
                buckets: cachedHook.buckets,
                localStats: localStats,
                source: .statusHook,
                fetchedAt: cachedHook.capturedAt,
                errorMessage: nil,
                notes: ["Captured live from Claude Code statusLine hook."]
            )
        }

        // Layer 2: On-demand PTY /usage snapshot
        let workingDir = resolveTrustedWorkingDirectory()
        do {
            let capture = try await PTYRunner.runAndCapture(
                executable: executable,
                arguments: ["--safe-mode"],
                workingDirectory: workingDir,
                rows: 45,
                cols: 120,
                actions: [
                    PTYAction(delaySeconds: 2.8, input: "/usage"),
                    PTYAction(delaySeconds: 3.4, input: "\r"),
                    PTYAction(delaySeconds: 4.0, input: "\r")
                ],
                totalTimeoutSeconds: 13.0,
                settleAfterCompleteSeconds: 1.0,
                isComplete: { rendered in
                    let lowered = rendered.lowercased()
                    let hasBucket = lowered.contains("current session") || lowered.contains("current week")
                    let hasPct = lowered.contains("% used") || lowered.contains("%used") || lowered.contains("% left")
                    let stillLoading = lowered.contains("refreshing usage") || lowered.contains("loading")
                    return hasBucket && hasPct && !stillLoading
                }
            )

            let parsed = ClaudeUsageParser.parsePTYScreen(capture.screenText)
            if !parsed.buckets.isEmpty {
                let mergedAuth = ProviderAuthInfo(
                    status: .connected,
                    accountLabel: authInfo.accountLabel,
                    planName: authInfo.planName ?? parsed.planName,
                    cliPath: executable,
                    cliVersion: cliVersion
                )
                return ProviderSnapshot(
                    provider: id,
                    auth: mergedAuth,
                    buckets: parsed.buckets,
                    localStats: localStats,
                    source: .ptySnapshot,
                    fetchedAt: Date(),
                    errorMessage: nil,
                    notes: parsed.notes
                )
            }

            if let cachedHook {
                return ProviderSnapshot(
                    provider: id,
                    auth: authInfo,
                    buckets: cachedHook.buckets,
                    localStats: localStats,
                    source: .statusHook,
                    fetchedAt: cachedHook.capturedAt,
                    errorMessage: nil,
                    notes: ["Showing last Claude Code session hook snapshot."]
                )
            }

            return ProviderSnapshot(
                provider: id,
                auth: authInfo,
                buckets: [],
                localStats: localStats,
                source: localStats != nil ? .localLogs : .unavailable,
                fetchedAt: Date(),
                errorMessage: "Could not parse Claude /usage output. Try enabling the Status Hook in Accounts or signing in again."
            )
        } catch {
            if let cachedHook {
                return ProviderSnapshot(
                    provider: id,
                    auth: authInfo,
                    buckets: cachedHook.buckets,
                    localStats: localStats,
                    source: .statusHook,
                    fetchedAt: cachedHook.capturedAt,
                    errorMessage: nil,
                    notes: ["Showing cached hook data (live refresh failed: \(error.localizedDescription))."]
                )
            }

            return ProviderSnapshot(
                provider: id,
                auth: authInfo,
                buckets: [],
                localStats: localStats,
                source: localStats != nil ? .localLogs : .unavailable,
                fetchedAt: Date(),
                errorMessage: error.localizedDescription
            )
        }
    }

    private func readHookCache() -> (buckets: [QuotaBucket], capturedAt: Date, isFresh: Bool)? {
        guard let data = try? Data(contentsOf: hookManager.cacheFileURL) else {
            return nil
        }
        return ClaudeUsageParser.parseStatusLineCache(data, now: Date(), maxAgeSeconds: 300)
    }

    private func resolveTrustedWorkingDirectory() -> URL {
        let claudeConfigURL = CLIResolver.homeDirectory.appendingPathComponent(".claude.json")
        if let data = try? Data(contentsOf: claudeConfigURL),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let projects = root["projects"] as? [String: Any] {
            let fm = FileManager.default
            for (path, rawValue) in projects {
                guard let info = rawValue as? [String: Any],
                      let accepted = info["hasTrustDialogAccepted"] as? Bool,
                      accepted else {
                    continue
                }
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                    return URL(fileURLWithPath: path, isDirectory: true)
                }
            }
        }
        return CLIResolver.appSupportDirectory.appendingPathComponent("claude-probe", isDirectory: true)
    }

    private func collectLocalSessionStats(withinDays: Int = 7) -> LocalSessionStats? {
        let projectsRoot = CLIResolver.homeDirectory
            .appendingPathComponent(".claude", isDirectory: true)
            .appendingPathComponent("projects", isDirectory: true)
        let fm = FileManager.default
        guard fm.fileExists(atPath: projectsRoot.path),
              let enumerator = fm.enumerator(
                at: projectsRoot,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
              ) else {
            return nil
        }

        let cutoff = Date().addingTimeInterval(-Double(withinDays) * 86_400)
        var count = 0
        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension == "jsonl" else { continue }
            guard let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                  values.isRegularFile == true,
                  let modified = values.contentModificationDate,
                  modified >= cutoff else {
                continue
            }
            count += 1
        }
        guard count > 0 else { return nil }
        return LocalSessionStats(sessionCount: count, totalTokens: nil, estimatedCostUSD: nil, periodLabel: "Last \(withinDays)d")
    }
}
