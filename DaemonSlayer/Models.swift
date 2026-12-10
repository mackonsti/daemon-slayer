import Foundation

// MARK: - Constants

private let CATEGORY_TITLE_USER_AGENTS    = "User Agents"
private let CATEGORY_TITLE_SYSTEM_AGENTS  = "System Agents"
private let CATEGORY_TITLE_SYSTEM_DAEMONS = "System Daemons"

private let USER_AGENTS_RELATIVE_PATH = "Library/LaunchAgents"
private let SYSTEM_AGENTS_PATH        = "/Library/LaunchAgents"
private let SYSTEM_DAEMONS_PATH       = "/Library/LaunchDaemons"
private let USER_AGENTS_DISPLAY_PATH  = "~/Library/LaunchAgents"

private let LAUNCH_DOMAIN_GUI_FORMAT = "gui/%@"
/// Shared: also used by the remover for system-domain bootouts.
let LAUNCH_DOMAIN_SYSTEM = "system"

/// Jobs whose Label (or file name) starts with this are never offered for removal.
private let PROTECTED_LABEL_PREFIX = "com.apple."
private let ABSOLUTE_PATH_PREFIX = "/"

private let STATE_TEXT_RUNNING_FORMAT = "Running (PID %@)"
private let STATE_TEXT_LOADED         = "Loaded, not running"
private let STATE_TEXT_NOT_LOADED     = "Not loaded"
private let STATE_TEXT_UNKNOWN        = "Unknown"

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
    case loaded            // known to launchd, not currently running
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
    let program: String?          // resolved executable path, if any
    let arguments: [String]
    let runAtLoad: Bool?
    let keepAlive: String?
    let schedule: String?
    let associatedBundleIDs: [String]
    let parseError: String?
    var state: RuntimeState = .unknown

    var fileName: String { url.lastPathComponent }

    /// Apple's own jobs are never offered for removal.
    var isProtected: Bool { (label ?? fileName).lowercased().hasPrefix(PROTECTED_LABEL_PREFIX) }

    var binaryMissing: Bool {
        guard let p = program, p.hasPrefix(ABSOLUTE_PATH_PREFIX) else { return false }
        return !FileManager.default.fileExists(atPath: p)
    }
}

struct RemovalIssue: Identifiable {
    let id = UUID()
    let path: String
    let reason: String
    /// true = the file was still removed, only part of the operation had a problem.
    let partial: Bool
}
