import Darwin
import Foundation

public struct PTYAction: Sendable {
    public let delaySeconds: TimeInterval
    public let input: String

    public init(delaySeconds: TimeInterval, input: String) {
        self.delaySeconds = delaySeconds
        self.input = input
    }
}

public struct PTYCaptureResult: Sendable {
    public let screenText: String
    public let rawOutput: String
    public let completedEarly: Bool
}

public enum PTYError: Error, LocalizedError {
    case openPTYFailed(Int32)

    public var errorDescription: String? {
        switch self {
        case .openPTYFailed(let err):
            "Failed to allocate pseudo-terminal (errno \(err))."
        }
    }
}

public enum PTYRunner {
    public static func runAndCapture(
        executable: String,
        arguments: [String] = [],
        workingDirectory: URL,
        environment: [String: String]? = nil,
        rows: Int = 45,
        cols: Int = 120,
        actions: [PTYAction],
        totalTimeoutSeconds: TimeInterval = 12.0,
        settleAfterCompleteSeconds: TimeInterval = 0.45,
        isComplete: @escaping @Sendable (String) -> Bool
    ) async throws -> PTYCaptureResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let result = try executeSync(
                        executable: executable,
                        arguments: arguments,
                        workingDirectory: workingDirectory,
                        environment: environment,
                        rows: rows,
                        cols: cols,
                        actions: actions,
                        totalTimeoutSeconds: totalTimeoutSeconds,
                        settleAfterCompleteSeconds: settleAfterCompleteSeconds,
                        isComplete: isComplete
                    )
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func executeSync(
        executable: String,
        arguments: [String],
        workingDirectory: URL,
        environment: [String: String]?,
        rows: Int,
        cols: Int,
        actions: [PTYAction],
        totalTimeoutSeconds: TimeInterval,
        settleAfterCompleteSeconds: TimeInterval,
        isComplete: @Sendable (String) -> Bool
    ) throws -> PTYCaptureResult {
        try CLIResolver.ensureDirectory(workingDirectory)

        var masterFD: Int32 = -1
        var slaveFD: Int32 = -1
        var winSize = winsize(
            ws_row: UInt16(clamping: max(1, rows)),
            ws_col: UInt16(clamping: max(1, cols)),
            ws_xpixel: 0,
            ws_ypixel: 0
        )

        guard openpty(&masterFD, &slaveFD, nil, nil, &winSize) == 0 else {
            throw PTYError.openPTYFailed(errno)
        }

        var slaveClosed = false
        defer {
            if !slaveClosed {
                close(slaveFD)
            }
            if masterFD >= 0 {
                close(masterFD)
            }
        }

        let flags = fcntl(masterFD, F_GETFL)
        if flags >= 0 {
            _ = fcntl(masterFD, F_SETFL, flags | O_NONBLOCK)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory

        var env = environment ?? CLIResolver.augmentedEnvironment()
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        process.environment = env

        let slaveHandle = FileHandle(fileDescriptor: slaveFD, closeOnDealloc: false)
        process.standardInput = slaveHandle
        process.standardOutput = slaveHandle
        process.standardError = slaveHandle

        try process.run()
        close(slaveFD)
        slaveClosed = true

        defer {
            if process.isRunning {
                process.terminate()
                let deadline = Date().addingTimeInterval(0.8)
                while process.isRunning && Date() < deadline {
                    usleep(50_000)
                }
                if process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
            }
            process.waitUntilExit()
        }

        var screen = VirtualTerminalScreen(rows: rows, cols: cols)
        var rawData = Data()
        var pendingUTF8 = Data()
        let start = Date()
        var nextActionIndex = 0
        var completeDetectedAt: Date?
        var buffer = [UInt8](repeating: 0, count: 16384)
        var completedEarly = false

        while true {
            let now = Date()
            let elapsed = now.timeIntervalSince(start)
            if elapsed >= totalTimeoutSeconds {
                break
            }

            while nextActionIndex < actions.count && elapsed >= actions[nextActionIndex].delaySeconds {
                let bytes = Array(actions[nextActionIndex].input.utf8)
                writeAll(fd: masterFD, bytes: bytes)
                nextActionIndex += 1
            }

            var pfd = pollfd(fd: masterFD, events: Int16(POLLIN), revents: 0)
            let pollResult = poll(&pfd, 1, 100)
            if pollResult > 0 && (pfd.revents & Int16(POLLIN)) != 0 {
                while true {
                    let count = read(masterFD, &buffer, buffer.count)
                    if count > 0 {
                        let chunk = Data(buffer[0..<count])
                        let remainingRaw = ProcessRunner.maxOutputBytes - rawData.count
                        if remainingRaw > 0 {
                            rawData.append(chunk.prefix(remainingRaw))
                        }
                        pendingUTF8.append(chunk)

                        if chunk.range(of: Data("\u{1B}[6n".utf8)) != nil {
                            writeAll(fd: masterFD, bytes: Array("\u{1B}[1;1R".utf8))
                        }

                        if let decoded = decodeUTF8Prefix(&pendingUTF8) {
                            screen.feed(decoded)
                        }
                    } else if count == 0 {
                        break
                    } else {
                        if errno == EAGAIN || errno == EWOULDBLOCK {
                            break
                        }
                        break
                    }
                }
            }

            if nextActionIndex >= actions.count {
                let rendered = screen.renderedText()
                if completeDetectedAt == nil && isComplete(rendered) {
                    completeDetectedAt = Date()
                }
                if let detected = completeDetectedAt, Date().timeIntervalSince(detected) >= settleAfterCompleteSeconds {
                    completedEarly = true
                    break
                }
            }

            if !process.isRunning && (pfd.revents & Int16(POLLHUP)) != 0 {
                break
            }
        }

        if !pendingUTF8.isEmpty {
            let tail = String(decoding: pendingUTF8, as: UTF8.self)
            screen.feed(tail)
        }

        return PTYCaptureResult(
            screenText: screen.renderedText(),
            rawOutput: String(decoding: rawData, as: UTF8.self),
            completedEarly: completedEarly
        )
    }

    private static func writeAll(fd: Int32, bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        bytes.withUnsafeBufferPointer { ptr in
            var sent = 0
            while sent < ptr.count {
                let written = Darwin.write(fd, ptr.baseAddress! + sent, ptr.count - sent)
                if written > 0 {
                    sent += written
                } else if errno == EAGAIN || errno == EINTR {
                    usleep(10_000)
                } else {
                    break
                }
            }
        }
    }

    private static func decodeUTF8Prefix(_ data: inout Data) -> String? {
        guard !data.isEmpty else { return nil }
        if let str = String(data: data, encoding: .utf8) {
            data.removeAll(keepingCapacity: true)
            return str
        }
        // Trim up to 3 trailing incomplete UTF-8 continuation bytes
        for trim in 1...min(3, data.count) {
            let prefix = data.prefix(data.count - trim)
            if let str = String(data: prefix, encoding: .utf8) {
                data.removeFirst(data.count - trim)
                return str
            }
        }
        let lossy = String(decoding: data, as: UTF8.self)
        data.removeAll(keepingCapacity: true)
        return lossy
    }
}
