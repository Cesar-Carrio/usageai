import Foundation

public struct ProcessResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool

    public init(exitCode: Int32, stdout: String, stderr: String, timedOut: Bool) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
    }
}

public enum ProcessRunner {
    public static let maxOutputBytes = 2 * 1024 * 1024

    public static func run(
        executable: String,
        arguments: [String] = [],
        workingDirectory: URL? = nil,
        environment: [String: String]? = nil,
        timeoutSeconds: TimeInterval = 15.0
    ) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                process.environment = environment ?? CLIResolver.augmentedEnvironment()
                if let workingDirectory {
                    process.currentDirectoryURL = workingDirectory
                }

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe
                process.standardInput = FileHandle.nullDevice

                final class DataBox: @unchecked Sendable {
                    var data = Data()
                }
                let outBox = DataBox()
                let errBox = DataBox()
                let group = DispatchGroup()

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: error)
                    return
                }

                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    outBox.data = readBounded(handle: stdoutPipe.fileHandleForReading, limit: maxOutputBytes)
                    group.leave()
                }

                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    errBox.data = readBounded(handle: stderrPipe.fileHandleForReading, limit: maxOutputBytes)
                    group.leave()
                }

                let deadline = DispatchTime.now() + timeoutSeconds
                let doneSemaphore = DispatchSemaphore(value: 0)
                process.terminationHandler = { _ in
                    doneSemaphore.signal()
                }

                var timedOut = false
                if doneSemaphore.wait(timeout: deadline) == .timedOut {
                    timedOut = true
                    process.terminate()
                    if doneSemaphore.wait(timeout: .now() + 1.0) == .timedOut {
                        kill(process.processIdentifier, SIGKILL)
                        _ = doneSemaphore.wait(timeout: .now() + 1.0)
                    }
                }

                _ = group.wait(timeout: .now() + 2.0)

                let stdout = String(data: outBox.data, encoding: .utf8) ?? ""
                let stderr = String(data: errBox.data, encoding: .utf8) ?? ""
                continuation.resume(returning: ProcessResult(
                    exitCode: process.terminationStatus,
                    stdout: stdout,
                    stderr: stderr,
                    timedOut: timedOut
                ))
            }
        }
    }

    private static func readBounded(handle: FileHandle, limit: Int) -> Data {
        var collected = Data()
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty {
                break
            }
            let remaining = limit - collected.count
            if remaining > 0 {
                collected.append(chunk.prefix(remaining))
            }
        }
        return collected
    }
}
