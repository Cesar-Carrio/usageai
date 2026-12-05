import Foundation

public enum CLIResolver {
    public static var homeDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
    }

    public static var appSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? homeDirectory.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("UsageAI", isDirectory: true)
    }

    public static func standardSearchDirectories() -> [String] {
        let home = homeDirectory.path
        return [
            "\(home)/.local/bin",
            "\(home)/.grok/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin"
        ]
    }

    public static func augmentedEnvironment(base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = base
        let existingPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let parts = existingPath.split(separator: ":").map(String.init)
        var merged: [String] = []
        for dir in standardSearchDirectories() + parts {
            if !dir.isEmpty && !merged.contains(dir) {
                merged.append(dir)
            }
        }
        env["PATH"] = merged.joined(separator: ":")
        if env["HOME"] == nil {
            env["HOME"] = homeDirectory.path
        }
        return env
    }

    public static func isRegularExecutableFile(atPath path: String) -> Bool {
        guard !path.isEmpty,
              !path.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else {
            return false
        }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return false
        }
        return fm.isExecutableFile(atPath: path)
    }

    public static func resolve(_ cliName: String, customPath: String? = nil) -> String? {
        if let customPath {
            let trimmed = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let expanded = NSString(string: trimmed).expandingTildeInPath
                let standardized = URL(fileURLWithPath: expanded).standardizedFileURL.path
                if isRegularExecutableFile(atPath: standardized) {
                    return standardized
                }
            }
        }

        for dir in standardSearchDirectories() {
            let candidate = URL(fileURLWithPath: dir, isDirectory: true)
                .appendingPathComponent(cliName)
                .standardizedFileURL
                .path
            if isRegularExecutableFile(atPath: candidate) {
                return candidate
            }
        }

        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":").map(String.init) where !dir.isEmpty {
                let candidate = URL(fileURLWithPath: dir, isDirectory: true)
                    .appendingPathComponent(cliName)
                    .standardizedFileURL
                    .path
                if isRegularExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }

        return nil
    }

    public static func ensureDirectory(_ url: URL, permissions: Int = 0o700) throws {
        let fm = FileManager.default
        try fm.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: permissions]
        )
        try? fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
    }
}
