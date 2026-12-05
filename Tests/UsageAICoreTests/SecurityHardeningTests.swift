import Foundation
import Testing
@testable import UsageAICore

@Suite("SecurityHardening")
struct SecurityHardeningTests {
    @Test("CLIResolver rejects directories and control characters, accepts real executable")
    func cliResolverRejectsInvalidPaths() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("usageai-cli-sec-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // A directory has +x bit on macOS; must be rejected
        #expect(CLIResolver.isRegularExecutableFile(atPath: tempDir.path) == false)
        #expect(CLIResolver.resolve("definitely-missing-cli-\(UUID().uuidString)", customPath: tempDir.path) == nil)

        // Control characters / newlines must be rejected
        #expect(CLIResolver.isRegularExecutableFile(atPath: "/bin/sh\necho pwn") == false)
        #expect(CLIResolver.isRegularExecutableFile(atPath: "/bin/sh\0") == false)

        // Real executable file must succeed
        let scriptURL = tempDir.appendingPathComponent("mock-cli")
        try "#!/bin/sh\nexit 0\n".write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)

        #expect(CLIResolver.isRegularExecutableFile(atPath: scriptURL.path) == true)
        #expect(CLIResolver.resolve("mock-cli", customPath: scriptURL.path) == scriptURL.standardizedFileURL.path)
    }

    @Test("ClaudeStatusHookManager enforces 0700/0600 permissions, fd-3 input, and symlink defense")
    func hookPermissionsAndSymlinkDefense() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("usageai-hook-sec-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settingsURL = tempDir.appendingPathComponent("settings.json")
        let appSupportURL = tempDir.appendingPathComponent("AppSupport", isDirectory: true)
        try #"{"statusLine":{"type":"command","command":"echo hi"}}"#.write(to: settingsURL, atomically: true, encoding: .utf8)

        let manager = ClaudeStatusHookManager(settingsURL: settingsURL, appSupportURL: appSupportURL)
        try manager.install()

        let scriptAttrs = try FileManager.default.attributesOfItem(atPath: manager.hookScriptURL.path)
        let scriptPerms = (scriptAttrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(scriptPerms == 0o700)

        let backupAttrs = try FileManager.default.attributesOfItem(atPath: manager.previousCommandBackupURL.path)
        let backupPerms = (backupAttrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(backupPerms == 0o600)

        let scriptBody = try String(contentsOf: manager.hookScriptURL, encoding: .utf8)
        #expect(!scriptBody.contains("export INPUT"))
        #expect(scriptBody.contains("3<<<\"$INPUT\""))
        #expect(scriptBody.contains("0o600"))

        // Symlink defense: replace hook script with a symlink and verify install() throws
        try manager.uninstall()
        let decoyTarget = tempDir.appendingPathComponent("decoy.txt")
        try "decoy".write(to: decoyTarget, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: manager.hookScriptURL, withDestinationURL: decoyTarget)

        #expect(throws: HookInstallError.self) {
            try manager.install()
        }
    }
}
