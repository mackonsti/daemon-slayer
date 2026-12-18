import Foundation

// MARK: - Constants

private let CATEGORY_TITLE_USER_AGENTS = "User Agents"
private let CATEGORY_TITLE_SYSTEM_AGENTS = "System Agents"
private let CATEGORY_TITLE_SYSTEM_DAEMONS = "System Daemons"

private let USER_AGENTS_RELATIVE_PATH = "Library/LaunchAgents"
private let SYSTEM_AGENTS_PATH = "/Library/LaunchAgents"
private let SYSTEM_DAEMONS_PATH = "/Library/LaunchDaemons"
private let USER_AGENTS_DISPLAY_PATH = "~/Library/LaunchAgents"

private let LAUNCH_DOMAIN_GUI_FORMAT = "gui/%@"
/// Shared: also used by the remover for system-domain bootouts.
let LAUNCH_DOMAIN_SYSTEM = "system"

/// Jobs whose Label (or file name) starts with this are never offered for removal.
private let PROTECTED_LABEL_PREFIX = "com.apple."
private let HIDDEN_FILE_PREFIX = "."
private let ABSOLUTE_PATH_PREFIX = "/"

private let STATE_TEXT_RUNNING_FORMAT = "Running (PID %@)"
private let STATE_TEXT_LOADED = "Loaded, not running"
private let STATE_TEXT_NOT_LOADED = "Not in use"
private let STATE_TEXT_UNKNOWN = "Unknown"

// Problems shown both as the row's ⚠ tooltip and in the ⓘ popover
private let WARN_NO_LABEL = "No \"Label\" key: launchd cannot load this file\n(empty or neutralised stub plist)."
private let WARN_NO_PROGRAM = "No \"Program\" / \"ProgramArguments\" key found."
private let WARN_MISSING_BINARY = "Executable not found — likely left over\nfrom an uninstalled application?"
private let WARN_APPLE_IMPOSTOR = "Claims to be an Apple job (\"com.apple.\"),\nbut its executable is not signed by Apple."

// Problems found while reading the plist file (also shown in the ⓘ popover; used by Scanner.swift)
let FILE_KIND_DEVICE = "device"
let FILE_KIND_FOLDER = "folder"
let FILE_KIND_OTHER = "special file"
let FILE_KIND_PIPE = "named pipe"
let FILE_KIND_SOCKET = "socket"
let PARSE_ERROR_FORMAT = "Plist could not be parsed: %@"
let PARSE_ERROR_NOT_DICTIONARY = "Root object is not a dictionary"
let PARSE_ERROR_NOT_REGULAR_FORMAT = "Not an ordinary file (%@): it was not opened."
let PARSE_ERROR_TOO_LARGE_FORMAT = "File is too large for a plist (%@ MB): it was not opened."

/// The three locations the original script walks through.
enum Category: Int, CaseIterable, Identifiable {
    case userAgents, systemAgents, systemDaemons

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .userAgents:    return CATEGORY_TITLE_USER_AGENTS
        case .systemAgents:  return CATEGORY_TITLE_SYSTEM_AGENTS
        case .systemDaemons: return CATEGORY_TITLE_SYSTEM_DAEMONS
        }
    }

    var directory: URL {
        switch self {
        case .userAgents:
            return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(USER_AGENTS_RELATIVE_PATH, isDirectory: true)
        case .systemAgents:
            return URL(fileURLWithPath: SYSTEM_AGENTS_PATH, isDirectory: true)
        case .systemDaemons:
            return URL(fileURLWithPath: SYSTEM_DAEMONS_PATH, isDirectory: true)
        }
    }

    var displayPath: String {
        switch self {
        case .userAgents:    return USER_AGENTS_DISPLAY_PATH
        case .systemAgents:  return SYSTEM_AGENTS_PATH
        case .systemDaemons: return SYSTEM_DAEMONS_PATH
        }
    }

    /// launchd domain the job lives in once loaded.
    /// Agents (user and /Library) run in the logged-in user's GUI domain; daemons in the system domain.
    var launchDomain: String {
        switch self {
        case .userAgents, .systemAgents: return String(format: LAUNCH_DOMAIN_GUI_FORMAT, String(getuid()))
        case .systemDaemons:             return LAUNCH_DOMAIN_SYSTEM
        }
    }
}

enum RuntimeState: Equatable {
    case running(pid: Int)
    case loaded    // known to launchd, not currently running
    case notLoaded
    case unknown

    var description: String {
        switch self {
        case .running(let pid): return String(format: STATE_TEXT_RUNNING_FORMAT, String(pid))
        case .loaded:           return STATE_TEXT_LOADED
        case .notLoaded:        return STATE_TEXT_NOT_LOADED
        case .unknown:          return STATE_TEXT_UNKNOWN
        }
    }
}

struct LaunchItem: Identifiable {
    var id: String { url.path }
    let url: URL
    let category: Category
    let label: String?
    let program: String?    // resolved executable path, if any
    let arguments: [String]
    let runAtLoad: Bool?
    let keepAlive: String?
    let schedule: String?
    let associatedBundleIDs: [String]
    let parseError: String?
    var state: RuntimeState = .unknown
    /// Switched off in launchd (`launchctl disable`, or System Settings › Login Items).
    var isDisabled = false

    var fileName: String { url.lastPathComponent }

    /// Name starts with a dot: hidden in Finder, yet still loaded by launchd.
    var isHidden: Bool { fileName.hasPrefix(HIDDEN_FILE_PREFIX) }

    /// The Label (or file name) starts with "com.apple.*".
    var claimsApple: Bool { (label ?? fileName).lowercased().hasPrefix(PROTECTED_LABEL_PREFIX) }

    /// Set by the scanner: claims to be Apple's, but the executable is not signed by Apple.
    /// Starts false, so an item stays protected unless the check has shown otherwise.
    var isAppleImpostor = false

    /// Apple's own jobs are never offered for removal. A name alone is not enough: malware likes
    /// to call itself "com.apple.xxx", so the executable must really be signed by Apple.
    var isProtected: Bool { claimsApple && !isAppleImpostor }

    /// A program is set but its file does not exist. Set by the scanner, in the background, so
    /// drawing a row never touches the disk (a dead network volume could otherwise freeze the UI).
    var binaryMissing = false

    /// The file check behind `binaryMissing` (a path that never resolved to an absolute one counts as missing).
    static func isProgramMissing(_ program: String?) -> Bool {
        guard let p = program else { return false }
        return !p.hasPrefix(ABSOLUTE_PATH_PREFIX) || !FileManager.default.fileExists(atPath: p)
    }

    /// Everything wrong with this job (no disk access).
    ///  The single source for the row's ⚠️ / ⛔ icon and the popover.
    var warnings: [String] {
        if let e = parseError { return [e] }
        var w: [String] = []
        if label == nil { w.append(WARN_NO_LABEL) }
        if program == nil { w.append(WARN_NO_PROGRAM) } else if binaryMissing { w.append(WARN_MISSING_BINARY) }
        if isAppleImpostor { w.append(WARN_APPLE_IMPOSTOR) }
        return w
    }
}

struct RemovalIssue: Identifiable {
    let id = UUID()
    let path: String
    let reason: String
    /// true = the file was still removed, only part of the operation had a problem.
    let partial: Bool
}
