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

/// Programs that run whatever script or command they are given. Compared with the program's whole
/// file name (never a part of it, so "AshBinary" or "shell" do not match "sh"), in lower case, with
/// an optional version tail of digits and dots ("python3.11", "perl5.30.2").
private let INTERPRETER_NAMES = ["sh", "bash", "zsh", "dash", "ksh", "csh", "tcsh", "python",
                                 "python3", "perl", "ruby", "php", "tclsh", "expect", "swift",
                                 "osascript", "env", "open", "xcrun"]
private let INTERPRETER_VERSION_CHARACTERS = CharacterSet(charactersIn: "0123456789.")

/// Jobs whose Label (or file name) starts with this are never offered for removal.
private let PROTECTED_LABEL_PREFIX = "com.apple."
private let HIDDEN_FILE_PREFIX = "."
private let ABSOLUTE_PATH_PREFIX = "/"

private let STATE_TEXT_RUNNING_FORMAT = "Running (PID %@)"
private let STATE_TEXT_LOADED = "Loaded; not running"
private let STATE_TEXT_NOT_LOADED = "Not loaded"
private let STATE_TEXT_UNKNOWN = "Unknown"

// Problems shown both as the row's ⚠ tooltip and in the ⓘ popover
private let WARN_NO_LABEL = "No \"Label\" key found: launchd cannot load this file\n(empty or neutralised stub plist)."
private let WARN_NO_PROGRAM = "No \"Program\" or \"ProgramArguments\" key found."
private let WARN_MISSING_BINARY = "Executable not found — likely left over\nfrom an uninstalled application?"
private let WARN_APPLE_INTERPRETER = "Apple-named job that runs a script interpreter:\nwhat it really runs cannot be verified."
private let WARN_LABEL_ELSEWHERE_FORMAT = "This same Label is used by another loaded job:\n%@"
private let WARN_APPLE_IMPOSTOR = "Claims to be an Apple job (\"com.apple.*\"),\nbut its executable is not signed by Apple."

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

    /// Set by the scanner: launchd loaded this Label from another file (its path),
    /// so the job launchd knows under this name is not this one.
    var labelOwner: String?

    var fileName: String { url.lastPathComponent }

    /// Name starts with a dot: hidden in Finder, yet still loaded by launchd.
    var isHidden: Bool { fileName.hasPrefix(HIDDEN_FILE_PREFIX) }

    /// The Label (or file name) starts with "com.apple.*".
    var claimsApple: Bool { (label ?? fileName).lowercased().hasPrefix(PROTECTED_LABEL_PREFIX) }

    /// Set by the scanner: claims to be Apple's, but the executable is not signed by Apple.
    /// Starts false, so an item stays protected unless the check has shown otherwise.
    var isAppleImpostor = false

    /// The user unlocked this job for the current session (set by the store, see `canBeUnlocked`).
    var isUnlocked = false

    /// The program is a script interpreter (see INTERPRETER_NAMES): the script or command
    /// it is given is what really runs, and that is not covered by the program's signature.
    var runsInterpreter: Bool { LaunchItem.isInterpreter(program) }

    /// Does this exact file name (not a part of it) belong to an interpreter, with an optional version tail?
    static func isInterpreter(_ program: String?) -> Bool {
        guard let p = program else { return false }
        let name = (p as NSString).lastPathComponent.lowercased()
        return INTERPRETER_NAMES.contains { known in
            guard name.hasPrefix(known) else { return false }
            return name.dropFirst(known.count).unicodeScalars.allSatisfy(INTERPRETER_VERSION_CHARACTERS.contains)
        }
    }

    /// Apple's name and Apple's signature, but the program is an interpreter: still protected,
    /// with a warning, and the only kind of protected job the user may unlock. A genuine Apple
    /// job that runs an ordinary program can never be unlocked.
    var canBeUnlocked: Bool { claimsApple && !isAppleImpostor && runsInterpreter }

    /// Apple's own jobs are never offered for removal. A name alone is not enough: malware likes
    /// to call itself "com.apple.xxx", so the executable must really be signed by Apple.
    /// (Unless the user unlocked it, which is only possible for a `canBeUnlocked` job.)
    var isProtected: Bool { claimsApple && !isAppleImpostor && !isUnlocked }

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
        if canBeUnlocked { w.append(WARN_APPLE_INTERPRETER) }
        if let owner = labelOwner { w.append(String(format: WARN_LABEL_ELSEWHERE_FORMAT, owner)) }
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
