import AppKit
import Foundation
import UsageAICore

enum TerminalLauncher {
    @discardableResult
    static func openAndRun(executable: String, arguments: [String]) -> Bool {
        guard CLIResolver.isRegularExecutableFile(atPath: executable),
              !containsControlCharacters(executable),
              arguments.allSatisfy({ !containsControlCharacters($0) }) else {
            return false
        }

        let quotedParts = ([executable] + arguments).map { shellSingleQuoted($0) }
        let command = quotedParts.joined(separator: " ")

        let escapedForAppleScript = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let scriptSource = """
        tell application "Terminal"
            activate
            do script "\(escapedForAppleScript)"
        end tell
        """
        if let script = NSAppleScript(source: scriptSource) {
            var errorDict: NSDictionary?
            script.executeAndReturnError(&errorDict)
            if errorDict == nil {
                return true
            }
        }

        // Fallback: write a self-cleaning 0700 .command file inside private Application Support
        let runDir = CLIResolver.appSupportDirectory.appendingPathComponent("run", isDirectory: true)
        do {
            try CLIResolver.ensureDirectory(CLIResolver.appSupportDirectory, permissions: 0o700)
            try CLIResolver.ensureDirectory(runDir, permissions: 0o700)
            let fileURL = runDir.appendingPathComponent("login-\(UUID().uuidString).command")
            let scriptText = "#!/bin/bash\nrm -f -- \"$0\"\nexec \(command)\n"
            try scriptText.write(to: fileURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fileURL.path)
            return NSWorkspace.shared.open(fileURL)
        } catch {
            return false
        }
    }

    private static func containsControlCharacters(_ value: String) -> Bool {
        value.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
    }

    private static func shellSingleQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }
}
