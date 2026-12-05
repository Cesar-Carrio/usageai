import Foundation

public protocol UsageProvider: Sendable {
    var id: AIProviderID { get }
    func fetch(customCLIPath: String?, forceLive: Bool) async -> ProviderSnapshot
}

enum ProviderHelpers {
    static func fetchCLIVersion(executable: String) async -> String? {
        guard let result = try? await ProcessRunner.run(
            executable: executable,
            arguments: ["--version"],
            timeoutSeconds: 4.0
        ), result.exitCode == 0 else {
            return nil
        }
        let line = result.stdout
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        return line
    }
}
