import Foundation

public struct AntigravityProvider: UsageProvider {
    public let id: AIProviderID = .antigravity

    public init() {}

    public func fetch(customCLIPath: String?, forceLive: Bool) async -> ProviderSnapshot {
        guard let executable = CLIResolver.resolve(id.cliName, customPath: customCLIPath) else {
            return ProviderSnapshot(
                provider: id,
                auth: ProviderAuthInfo(status: .cliMissing),
                source: .unavailable,
                fetchedAt: Date(),
                errorMessage: "Antigravity CLI (agy) was not found. Install it or set its path in Accounts."
            )
        }

        async let versionTask = ProviderHelpers.fetchCLIVersion(executable: executable)

        do {
            let result = try await ProcessRunner.run(
                executable: executable,
                arguments: ["usage", "--json"],
                timeoutSeconds: 15.0
            )
            let cliVersion = await versionTask

            if result.timedOut {
                return ProviderSnapshot(
                    provider: id,
                    auth: ProviderAuthInfo(status: .unknown, cliPath: executable, cliVersion: cliVersion),
                    source: .unavailable,
                    fetchedAt: Date(),
                    errorMessage: "agy usage timed out."
                )
            }

            let combined = (result.stdout + "\n" + result.stderr).lowercased()
            if result.exitCode != 0 {
                let isAuthIssue = combined.contains("login") ||
                    combined.contains("sign in") ||
                    combined.contains("authenticate") ||
                    combined.contains("unauthorized") ||
                    combined.contains("not logged")
                return ProviderSnapshot(
                    provider: id,
                    auth: ProviderAuthInfo(
                        status: isAuthIssue ? .signedOut : .unknown,
                        cliPath: executable,
                        cliVersion: cliVersion
                    ),
                    source: .unavailable,
                    fetchedAt: Date(),
                    errorMessage: isAuthIssue
                        ? "Sign in to Antigravity to view quota."
                        : (result.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "agy usage exited with code \(result.exitCode)."
                            : result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
                )
            }

            guard let jsonData = result.stdout.data(using: .utf8) else {
                throw ParserError.invalidFormat("Empty output from agy usage.")
            }

            let parsed = try AntigravityUsageParser.parse(jsonData: jsonData)
            return ProviderSnapshot(
                provider: id,
                auth: ProviderAuthInfo(
                    status: .connected,
                    accountLabel: "Google Account",
                    planName: "Antigravity",
                    cliPath: executable,
                    cliVersion: cliVersion
                ),
                buckets: parsed.buckets,
                localStats: nil,
                source: .liveCLI,
                fetchedAt: Date(),
                errorMessage: nil,
                notes: parsed.notes
            )
        } catch {
            let cliVersion = await versionTask
            let msg = error.localizedDescription
            let isAuthIssue = msg.lowercased().contains("login") ||
                msg.lowercased().contains("sign in") ||
                msg.lowercased().contains("auth")
            return ProviderSnapshot(
                provider: id,
                auth: ProviderAuthInfo(
                    status: isAuthIssue ? .signedOut : .unknown,
                    cliPath: executable,
                    cliVersion: cliVersion
                ),
                source: .unavailable,
                fetchedAt: Date(),
                errorMessage: msg
            )
        }
    }
}
