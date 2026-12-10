import Foundation

// MARK: - Constants (shared: the tool paths are used by other files too)

let TOOL_LAUNCHCTL = "/bin/launchctl"
let TOOL_CODESIGN  = "/usr/bin/codesign"
let TOOL_OSASCRIPT = "/usr/bin/osascript"

private let SHELL_ALLOWED_TOOLS: Set<String> = [TOOL_LAUNCHCTL, TOOL_CODESIGN, TOOL_OSASCRIPT]
private let SHELL_ENV_PATH = "/usr/bin:/bin:/usr/sbin:/sbin"
private let SHELL_ENV_LANG = "en_US.UTF-8"
private let SHELL_DEFAULT_TIMEOUT_SECONDS: TimeInterval = 15
private let SHELL_POLL_INTERVAL_MICROSECONDS: useconds_t = 20_000
private let SHELL_TERMINATE_GRACE_SECONDS = 2
private let SHELL_STATUS_LAUNCH_FAILED: Int32 = -1
private let SHELL_STATUS_TIMED_OUT: Int32 = -2
private let SHELL_MSG_NOT_ALLOWED = "Refusing to run non-allowlisted tool %@"
private let SHELL_MSG_TIMED_OUT = "Timed out after %@s"
private let SHELL_SINGLE_QUOTE = "'"
private let SHELL_ESCAPED_SINGLE_QUOTE = "'\\''"
private let APPLESCRIPT_QUOTE = "\""
private let APPLESCRIPT_ESCAPED_QUOTE = "\\\""
private let APPLESCRIPT_BACKSLASH = "\\"
private let APPLESCRIPT_ESCAPED_BACKSLASH = "\\\\"

/// Minimal, guarded process runner.
/// - Only allowlisted absolute executable paths are accepted (no PATH lookup, no shell).
/// - Arguments are passed as an array, never interpolated into a shell string.
/// - Every call has a timeout so a hung tool cannot freeze the app.
enum Shell {
    struct Result {
        let status: Int32
        let stdout: String
        let stderr: String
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

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline { usleep(SHELL_POLL_INTERVAL_MICROSECONDS) }
        if process.isRunning {
            process.terminate()
            _ = group.wait(timeout: .now() + .seconds(SHELL_TERMINATE_GRACE_SECONDS))
            return Result(status: SHELL_STATUS_TIMED_OUT, stdout: "",
                          stderr: String(format: SHELL_MSG_TIMED_OUT, String(Int(timeout))))
        }
        process.waitUntilExit()
        group.wait()
        return Result(status: process.terminationStatus,
                      stdout: String(decoding: outData, as: UTF8.self),
                      stderr: String(decoding: errData, as: UTF8.self))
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
