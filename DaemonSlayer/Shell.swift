//
//  Copyright (C) 2026 Konstantinos Giannakas
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <https://www.gnu.org/licenses/>.
//

import Foundation

// MARK: - Constants (shared: the tool paths are used by other files too)

let TOOL_LAUNCHCTL = "/bin/launchctl"
let TOOL_CODESIGN  = "/usr/bin/codesign"
let TOOL_OSASCRIPT = "/usr/bin/osascript"

private let SHELL_ALLOWED_TOOLS: Set<String> = [TOOL_LAUNCHCTL, TOOL_CODESIGN, TOOL_OSASCRIPT]
private let SHELL_ENV_PATH = "/usr/bin:/bin:/usr/sbin:/sbin"
private let SHELL_ENV_LANG = "en_US.UTF-8"
private let SHELL_DEFAULT_TIMEOUT_SECONDS: TimeInterval = 15
private let SHELL_TERMINATE_GRACE_SECONDS = 2
private let SHELL_STATUS_LAUNCH_FAILED: Int32 = -1
private let SHELL_STATUS_TIMED_OUT: Int32 = -2
private let SHELL_MSG_NOT_ALLOWED = "Refusing to run non-allowlisted tool %@"
private let SHELL_MSG_TIMED_OUT = "Timed-out after %@ sec."
private let SHELL_SINGLE_QUOTE = "'"
private let SHELL_ESCAPED_SINGLE_QUOTE = "'\\''"
private let APPLESCRIPT_QUOTE = "\""
private let APPLESCRIPT_ESCAPED_QUOTE = "\\\""
private let APPLESCRIPT_BACKSLASH = "\\"
private let APPLESCRIPT_ESCAPED_BACKSLASH = "\\\\"

// Administrator step: one standard macOS password dialog, with our own text in it
private let APPLESCRIPT_ADMIN_FORMAT = "do shell script %@ with administrator privileges with prompt %@ without altering line endings"
private let OSASCRIPT_EXPRESSION_FLAG = "-e"
private let ADMIN_TIMEOUT_SECONDS: TimeInterval = 300
private let APPLESCRIPT_USER_CANCELLED = "-128"   // AppleScript error number for "User canceled"

/// Minimal, guarded process runner.
/// - Only allowlisted absolute executable paths are accepted (no PATH lookup, no shell).
/// - Arguments are passed as an array, never interpolated into a shell string.
/// - Every call has a timeout so a hung tool cannot freeze the app.
enum Shell {
    struct Result {
        let status: Int32
        let stdout: String
        let stderr: String
        var timedOut: Bool { status == SHELL_STATUS_TIMED_OUT }
        var output: String { (stdout + stderr).trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval = SHELL_DEFAULT_TIMEOUT_SECONDS) -> Result {
        guard SHELL_ALLOWED_TOOLS.contains(executable) else {
            return Result(status: SHELL_STATUS_LAUNCH_FAILED, stdout: "",
                          stderr: String(format: SHELL_MSG_NOT_ALLOWED, executable))
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ["PATH": SHELL_ENV_PATH, "LANG": SHELL_ENV_LANG]
        let outPipe = Pipe(), errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice
        // Exit is signalled the moment it happens (no polling; waitUntilExit() would add up to
        // ~50 ms per call on a background thread, which made every scan many times slower).
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }

        do { try process.run() } catch {
            return Result(status: SHELL_STATUS_LAUNCH_FAILED, stdout: "", stderr: error.localizedDescription)
        }

        // Drain both pipes concurrently so a full stderr buffer cannot deadlock stdout.
        var outData = Data(), errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async { outData = outPipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        group.enter()
        DispatchQueue.global().async { errData = errPipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }

        if exited.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if group.wait(timeout: .now() + .seconds(SHELL_TERMINATE_GRACE_SECONDS)) == .timedOut, process.isRunning {
                kill(process.processIdentifier, SIGKILL)   // ignored the polite request: force it
            }
            return Result(status: SHELL_STATUS_TIMED_OUT, stdout: "",
                          stderr: String(format: SHELL_MSG_TIMED_OUT, String(Int(timeout))))
        }
        group.wait()
        return Result(status: process.terminationStatus,
                      stdout: String(decoding: outData, as: UTF8.self),
                      stderr: String(decoding: errData, as: UTF8.self))
    }

    /// Runs a shell script as root behind the standard macOS administrator password dialog,
    /// whose main text is `prompt`. Shared by Remove and Enable/Disable. The script must quote
    /// every argument with `quote(_:)`; it reaches osascript as one escaped AppleScript literal.
    static func runAsAdmin(_ script: String, prompt: String) -> Result {
        let apple = String(format: APPLESCRIPT_ADMIN_FORMAT, appleScriptLiteral(script), appleScriptLiteral(prompt))
        return run(TOOL_OSASCRIPT, [OSASCRIPT_EXPRESSION_FLAG, apple], timeout: ADMIN_TIMEOUT_SECONDS)
    }

    /// true if a runAsAdmin result means the user pressed Cancel in the password dialog.
    static func wasCancelled(_ r: Result) -> Bool {
        r.status != 0 && r.stderr.contains(APPLESCRIPT_USER_CANCELLED)
    }

    /// POSIX single-quote escaping: abc'd -> 'abc'\''d'
    static func quote(_ s: String) -> String {
        SHELL_SINGLE_QUOTE + s.replacingOccurrences(of: SHELL_SINGLE_QUOTE, with: SHELL_ESCAPED_SINGLE_QUOTE) + SHELL_SINGLE_QUOTE
    }

    /// Escape a string for use inside an AppleScript "..." literal.
    static func appleScriptLiteral(_ s: String) -> String {
        APPLESCRIPT_QUOTE
            + s.replacingOccurrences(of: APPLESCRIPT_BACKSLASH, with: APPLESCRIPT_ESCAPED_BACKSLASH)
               .replacingOccurrences(of: APPLESCRIPT_QUOTE, with: APPLESCRIPT_ESCAPED_QUOTE)
            + APPLESCRIPT_QUOTE
    }
}
