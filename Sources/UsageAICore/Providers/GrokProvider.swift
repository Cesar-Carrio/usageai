import Foundation

public struct GrokProvider: UsageProvider {
    public let id: AIProviderID = .grok

    public init() {}

    public func fetch(customCLIPath: String?, forceLive: Bool) async -> ProviderSnapshot {
        guard let executable = CLIResolver.resolve(id.cliName, customPath: customCLIPath) else {
            return ProviderSnapshot(
                provider: id,
                auth: ProviderAuthInfo(status: .cliMissing),
                source: .unavailable,
                fetchedAt: Date(),
                errorMessage: "Grok CLI (grok) was not found. Install it or set its path in Accounts."
            )
        }

        async let versionTask = ProviderHelpers.fetchCLIVersion(executable: executable)
        let authFileURL = CLIResolver.homeDirectory
            .appendingPathComponent(".grok", isDirectory: true)
            .appendingPathComponent("auth.json")
        let hasAuthFile = FileManager.default.fileExists(atPath: authFileURL.path)
        let localStats = GrokUsageParser.aggregateLocalSignals()

        if !hasAuthFile {
            let cliVersion = await versionTask
            return ProviderSnapshot(
                provider: id,
                auth: ProviderAuthInfo(status: .signedOut, cliPath: executable, cliVersion: cliVersion),
                localStats: localStats,
                source: .unavailable,
                fetchedAt: Date(),
                errorMessage: "Sign in to Grok Build in Accounts to view usage."
            )
        }

        // Layer 1: Try `grok usage --json` (works when daemon route is active)
        if let cliResult = try? await ProcessRunner.run(
            executable: executable,
            arguments: ["usage", "--json"],
            timeoutSeconds: 6.0
        ), cliResult.exitCode == 0,
           let data = cliResult.stdout.data(using: .utf8),
           let parsed = GrokUsageParser.parseDaemonJSON(data) {
            let cliVersion = await versionTask
            return ProviderSnapshot(
                provider: id,
                auth: ProviderAuthInfo(
                    status: .connected,
                    accountLabel: "Signed in",
                    planName: parsed.planName ?? "Grok",
                    cliPath: executable,
                    cliVersion: cliVersion
                ),
                buckets: parsed.buckets,
                localStats: localStats,
                source: .liveCLI,
                fetchedAt: Date(),
                errorMessage: nil,
                notes: parsed.notes
            )
        }

        // Layer 2: PTY `/usage` snapshot from empty probe directory
        let probeDir = CLIResolver.appSupportDirectory.appendingPathComponent("grok-probe", isDirectory: true)
        do {
            let capture = try await PTYRunner.runAndCapture(
                executable: executable,
                arguments: [],
                workingDirectory: probeDir,
                rows: 45,
                cols: 120,
                actions: [
                    PTYAction(delaySeconds: 2.8, input: "/usage"),
                    PTYAction(delaySeconds: 3.4, input: "\r")
                ],
                totalTimeoutSeconds: 12.0,
                settleAfterCompleteSeconds: 0.65,
                isComplete: { rendered in
                    let lowered = rendered.lowercased()
                    let hasHeader = lowered.contains("limit") && lowered.contains("usage limit")
                    let hasPct = rendered.contains("%")
                    let hasReset = lowered.contains("resets:") || lowered.contains("managed by your team")
                    return (hasHeader && hasPct && hasReset) || lowered.contains("managed by your team")
                }
            )

            let cliVersion = await versionTask
            let parsed = GrokUsageParser.parsePTYScreen(capture.screenText)
            if !parsed.buckets.isEmpty {
                return ProviderSnapshot(
                    provider: id,
                    auth: ProviderAuthInfo(
                        status: .connected,
                        accountLabel: "Signed in",
                        planName: parsed.planName ?? "SuperGrok",
                        cliPath: executable,
                        cliVersion: cliVersion
                    ),
                    buckets: parsed.buckets,
                    localStats: localStats,
                    source: .ptySnapshot,
                    fetchedAt: Date(),
                    errorMessage: nil,
                    notes: parsed.notes
                )
            }

            if !parsed.notes.isEmpty {
                return ProviderSnapshot(
                    provider: id,
                    auth: ProviderAuthInfo(
                        status: .connected,
                        accountLabel: "Team Account",
                        planName: parsed.planName,
                        cliPath: executable,
                        cliVersion: cliVersion
                    ),
                    buckets: [],
                    localStats: localStats,
                    source: .ptySnapshot,
                    fetchedAt: Date(),
                    errorMessage: nil,
                    notes: parsed.notes
                )
            }

            let lowered = capture.screenText.lowercased()
            let needsLogin = lowered.contains("sign in") || lowered.contains("log in") || lowered.contains("authenticate")
            return ProviderSnapshot(
                provider: id,
                auth: ProviderAuthInfo(
                    status: needsLogin ? .signedOut : .unknown,
                    cliPath: executable,
                    cliVersion: cliVersion
                ),
                buckets: [],
                localStats: localStats,
                source: localStats != nil ? .localLogs : .unavailable,
                fetchedAt: Date(),
                errorMessage: needsLogin
                    ? "Grok session expired. Sign in again in Accounts."
                    : "Could not read Grok /usage output."
            )
        } catch {
            let cliVersion = await versionTask
            return ProviderSnapshot(
                provider: id,
                auth: ProviderAuthInfo(status: .unknown, cliPath: executable, cliVersion: cliVersion),
                localStats: localStats,
                source: localStats != nil ? .localLogs : .unavailable,
                fetchedAt: Date(),
                errorMessage: error.localizedDescription
            )
        }
    }
}
