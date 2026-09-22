// SPDX-License-Identifier: MIT

import Foundation

/// Errors surfaced by `ProcessRunner`.
enum ProcessError: Error, Equatable {
    case launchFailed(String)
    case timedOut
    case nonZeroExit(Int32, stderr: String)
}

/// Runs external tools with bounded time and buffered output.
///
/// Design constraints:
/// - Executables are addressed by absolute path and arguments are passed as an
///   array; no shell string interpolation is ever performed.
/// - Output pipes are drained on background queues before waiting, so large
///   output cannot deadlock the caller.
/// - A wall-clock timeout terminates the child process instead of hanging the
///   menu bar app forever.
enum ProcessRunner {
    struct Result {
        let stdout: String
        let stderr: String
        let exitCode: Int32
    }

    static func run(
        executablePath: String,
        arguments: [String] = [],
        input: String? = nil,
        timeout: TimeInterval = 10
    ) -> Swift.Result<Result, ProcessError> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        if let input {
            let stdinPipe = Pipe()
            process.standardInput = stdinPipe
            // write(contentsOf:) reports failures as Swift errors; the plain
            // write(_:) variant raises an Obj-C exception on a broken pipe
            // (child exited early) and would crash the app.
            let data = Data(input.utf8)
            try? stdinPipe.fileHandleForWriting.write(contentsOf: data)
            try? stdinPipe.fileHandleForWriting.close()
        } else {
            process.standardInput = FileHandle.nullDevice
        }

        do {
            try process.run()
        } catch {
            return .failure(.launchFailed(error.localizedDescription))
        }

        let group = DispatchGroup()
        let readQueue = DispatchQueue(label: "dev.studiorizi.savebattery.pipereader", attributes: .concurrent)
        var stdoutData = Data()
        var stderrData = Data()

        group.enter()
        readQueue.async {
            stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        readQueue.async {
            stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        let waitOutcome = group.wait(timeout: .now() + timeout)
        if waitOutcome == .timedOut {
            if process.isRunning {
                process.terminate()
                // Give the child a short grace period; escalate to kill if needed.
                let deadline = Date().addingTimeInterval(2)
                while process.isRunning && Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.05)
                }
                if process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
            }
            // Bounded wait: a grandchild that inherited the pipe could keep
            // the readers blocked forever; abandon them instead of hanging.
            _ = group.wait(timeout: .now() + 2)
            return .failure(.timedOut)
        }

        process.waitUntilExit()

        let stdout = String(data: stdoutData, encoding: .utf8) ?? ""
        let stderr = String(data: stderrData, encoding: .utf8) ?? ""
        let code = process.terminationStatus

        if code == 0 {
            return .success(Result(stdout: stdout, stderr: stderr, exitCode: code))
        }
        return .failure(.nonZeroExit(code, stderr: stderr))
    }
}
