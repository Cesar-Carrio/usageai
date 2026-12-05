import Foundation

public enum HookInstallError: Error, LocalizedError {
    case symlinkDetected(URL)

    public var errorDescription: String? {
        switch self {
        case .symlinkDetected(let url):
            "Refusing to write to symbolic link at \(url.path)."
        }
    }
}

public struct ClaudeStatusHookManager: Sendable {
    public let settingsURL: URL
    public let appSupportURL: URL

    public var hookScriptURL: URL {
        appSupportURL.appendingPathComponent("claude-statusline-hook.sh")
    }

    public var cacheFileURL: URL {
        appSupportURL.appendingPathComponent("claude-rate-limits.json")
    }

    public var previousCommandBackupURL: URL {
        appSupportURL.appendingPathComponent("claude-previous-statusline.txt")
    }

    public init(
        settingsURL: URL = CLIResolver.homeDirectory
            .appendingPathComponent(".claude", isDirectory: true)
            .appendingPathComponent("settings.json"),
        appSupportURL: URL = CLIResolver.appSupportDirectory
    ) {
        self.settingsURL = settingsURL
        self.appSupportURL = appSupportURL
    }

    public func isInstalled() -> Bool {
        guard let data = try? Data(contentsOf: settingsURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let statusLine = json["statusLine"] as? [String: Any],
              let command = statusLine["command"] as? String else {
            return false
        }
        return command == hookScriptURL.path && CLIResolver.isRegularExecutableFile(atPath: hookScriptURL.path)
    }

    public func install() throws {
        try CLIResolver.ensureDirectory(appSupportURL, permissions: 0o700)
        try CLIResolver.ensureDirectory(settingsURL.deletingLastPathComponent(), permissions: 0o700)

        try ensureNotSymlink(hookScriptURL)
        try ensureNotSymlink(cacheFileURL)
        try ensureNotSymlink(previousCommandBackupURL)
        try ensureNotSymlink(settingsURL)

        var settingsDict: [String: Any] = [:]
        if let existingData = try? Data(contentsOf: settingsURL),
           let parsed = try? JSONSerialization.jsonObject(with: existingData) as? [String: Any] {
            settingsDict = parsed
        }

        // Preserve any pre-existing statusLine command so we forward stdin & stdout to it.
        var previousCommand: String?
        if let currentStatusLine = settingsDict["statusLine"] as? [String: Any],
           let existingCmd = currentStatusLine["command"] as? String,
           existingCmd != hookScriptURL.path {
            previousCommand = existingCmd
            try existingCmd.write(to: previousCommandBackupURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: previousCommandBackupURL.path)
        } else if let saved = try? String(contentsOf: previousCommandBackupURL, encoding: .utf8) {
            let trimmed = saved.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                previousCommand = trimmed
            }
        }

        let scriptContent = buildHookScript(previousCommand: previousCommand)
        try scriptContent.write(to: hookScriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: hookScriptURL.path)

        settingsDict["statusLine"] = [
            "type": "command",
            "command": hookScriptURL.path
        ]

        let updatedData = try JSONSerialization.data(
            withJSONObject: settingsDict,
            options: [.prettyPrinted, .sortedKeys]
        )
        try updatedData.write(to: settingsURL, options: .atomic)
    }

    public func uninstall() throws {
        try ensureNotSymlink(settingsURL)

        if let existingData = try? Data(contentsOf: settingsURL),
           var settingsDict = try? JSONSerialization.jsonObject(with: existingData) as? [String: Any] {
            if let currentStatusLine = settingsDict["statusLine"] as? [String: Any],
               let existingCmd = currentStatusLine["command"] as? String,
               existingCmd == hookScriptURL.path {
                if let saved = try? String(contentsOf: previousCommandBackupURL, encoding: .utf8) {
                    let trimmed = saved.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        settingsDict["statusLine"] = [
                            "type": "command",
                            "command": trimmed
                        ]
                    } else {
                        settingsDict.removeValue(forKey: "statusLine")
                    }
                } else {
                    settingsDict.removeValue(forKey: "statusLine")
                }

                let updatedData = try JSONSerialization.data(
                    withJSONObject: settingsDict,
                    options: [.prettyPrinted, .sortedKeys]
                )
                try updatedData.write(to: settingsURL, options: .atomic)
            }
        }

        try? FileManager.default.removeItem(at: hookScriptURL)
        try? FileManager.default.removeItem(at: previousCommandBackupURL)
    }

    private func ensureNotSymlink(_ url: URL) throws {
        var st = stat()
        if lstat(url.path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFLNK {
            throw HookInstallError.symlinkDetected(url)
        }
    }

    private func buildHookScript(previousCommand: String?) -> String {
        let cachePathEscaped = cacheFileURL.path.replacingOccurrences(of: "'", with: "'\"'\"'")
        let forwardLine: String
        if let previousCommand {
            let escapedCmd = previousCommand.replacingOccurrences(of: "'", with: "'\"'\"'")
            forwardLine = "printf '%s' \"$INPUT\" | /bin/sh -c '\(escapedCmd)'"
        } else {
            forwardLine = ":"
        }

        // Pass INPUT via file descriptor 3 instead of exporting into the environment.
        return """
        #!/bin/bash
        set -u
        umask 077
        INPUT="$(cat)"
        /usr/bin/python3 - '\(cachePathEscaped)' 3<<<"$INPUT" <<'PY' 2>/dev/null || true
        import json, os, sys, time
        cache_path = sys.argv[1]
        if os.path.islink(cache_path):
            sys.exit(0)
        with os.fdopen(3, "r", encoding="utf-8", errors="replace") as fd3:
            raw = fd3.read()
        if not raw:
            sys.exit(0)
        try:
            payload = json.loads(raw)
        except Exception:
            sys.exit(0)
        rate_limits = payload.get("rate_limits")
        if not isinstance(rate_limits, dict):
            sys.exit(0)
        out = {
            "captured_at": time.time(),
            "rate_limits": rate_limits,
            "model": payload.get("model"),
        }
        tmp = cache_path + ".tmp"
        if os.path.islink(tmp):
            sys.exit(0)
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(out, f)
        os.replace(tmp, cache_path)
        PY
        \(forwardLine)
        """
    }
}
