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

private let PLIST_SUFFIX = ".plist"  // same test as the scanner: a file named just ".plist" counts too
private let PATH_SEPARATOR = "/"

// Staging folder (root moves files here, then hands them back to the user)
private let OWNER_FORMAT = "%@:%@"  // uid:gid
private let STAGED_INDEX_PREFIX_PATTERN = "^[0-9]+-"  // the "<index>-" part of a staged name
private let STAGED_NAME_FORMAT = "%@-%@"  // <index>-<original file name>
private let STAGING_PERMISSIONS = 0o700

/// Inside the user's home: Library/Application Support/<app name>/Staging (the name is APP_NAME).
private let STAGING_RELATIVE_PATH = "Library/Application Support/\(APP_NAME)/Staging"

// launchctl
private let LAUNCHCTL_BOOTOUT = "bootout"
private let SERVICE_TARGET_FORMAT = "%@/%@"  // <domain>/<label>, e.g. gui/501/com.x or system/com.x

// Root script pieces
private let SCRIPT_PATH_EXPORT = "export PATH=/usr/bin:/bin:/usr/sbin:/sbin"
private let SCRIPT_EXIT = "exit 0"
private let SCRIPT_LINE_SEPARATOR = "\n"
private let SCRIPT_ARG_SEPARATOR = " "
private let SCRIPT_MOVE_FORMAT = "/bin/mv -n -- %@ %@ && /usr/sbin/chown -h %@ %@"  // src dst owner dst

/// A daemon is unloaded only once its plist really left the folder: nothing half-done if the move fails.
/// `-e` follows links (false for a link whose target is gone), so `-L` accepts the link itself.
private let SCRIPT_IF_STAGED_FORMAT = "{ [ -e %@ ] || [ -L %@ ]; } && %@"  // staged-path staged-path command

/// Runs a command and prints: DK<TAB>index<TAB>step<TAB>exit-code<TAB>message (tabs/newlines flattened)
private let SCRIPT_REPORT_FORMAT = "o=$( { %@; } 2>&1); rc=$?; printf 'DK\\t%@\\t%@\\t%%s\\t%%s\\n' \"$rc\" \"$(printf %%s \"$o\" | tr '\\t\\n' '  ')\""

/// Main text of the macOS password dialog (instead of the default "osascript wants to make changes").
private let ADMIN_PROMPT_FORMAT = "%@ needs your administrator password to unload and remove %@ item%@ from /Library."  // app name, count, plural suffix
private let ADMIN_PROMPT_PLURAL_SUFFIX = "s"
private let ADMIN_PROMPT_SINGULAR_COUNT = 1

// Report parsing
private let REPORT_MARKER = "DK"
private let REPORT_FIELD_SEPARATOR: Character = "\t"
private let REPORT_FIELD_COUNT = 5
private let REPORT_FIELD_MARKER = 0
private let REPORT_FIELD_INDEX = 1
private let REPORT_FIELD_STEP = 2
private let REPORT_FIELD_STATUS = 3
private let REPORT_FIELD_MESSAGE = 4
private let REPORT_STATUS_OK = "0"
private let REPORT_STEP_UNLOAD = "unload"
private let REPORT_STEP_MOVE = "move"
private let REPORT_KEY_FORMAT = "%@-%@"  // index-step
private let REPORT_MESSAGE_FORMAT = "%@: %@"  // status: message

// Messages shown to the user
private let MSG_REFUSED_OUTSIDE_FOLDER    = "Refused: file is not directly inside %@."
private let MSG_REFUSED_NOT_PLIST         = "Refused: not a .plist file."
private let MSG_REFUSED_APPLE_JOB         = "Refused: Apple system job."
private let MSG_FILE_GONE                 = "File no longer exists."
private let MSG_REFUSED_NOT_REGULAR       = "Refused: not a regular file."
private let MSG_UNLOAD_FAILED_FORMAT      = "Could not unload (launchctl %@)."
private let MSG_USER_UNLOAD_DETAIL_FORMAT = "%@: %@"  // status: output
private let MSG_TRASHED_STOPS_AT_LOGOUT   = " The plist was moved to the Trash; the job stops at next logout/restart."
private let MSG_TRASHED_STOPS_AT_RESTART  = " The plist was moved to the Trash; the job stops at next restart."
private let MSG_TRASH_FAILED_FORMAT       = "Could not move to Trash: %@"
private let MSG_STAGING_FAILED_FORMAT     = "Could not create staging folder: %@"
private let MSG_ADMIN_CANCELLED           = "Cancelled at the administrator password prompt; nothing was changed."
private let MSG_ADMIN_FAILED_FORMAT       = "Administrator step failed: %@"
private let MSG_NOT_REMOVED_FORMAT        = "File could not be removed%@."
private let MSG_DETAIL_IN_PARENS_FORMAT   = " (%@)"
private let MSG_KEPT_IN_STAGING_FORMAT    = "Removed from its folder, but could not be moved to the Trash (%@). It is kept at %@."
private let MSG_JOINER = " "

/// Unloads jobs and moves their plists to the Trash.
///
/// Guards:
///  • a path is only touched if it sits directly in one of the three known folders,
///    is a .plist file (an ordinary file, a link or a named pipe; never a folder, device or socket),
///    and is not a genuine Apple job (a com.apple.* name whose executable is signed by Apple);
///  • no shell is used for user-level work; root work is one generated script whose every
///    argument is single-quoted, run through one standard macOS admin prompt per batch;
///  • root never overwrites anything (`mv -n` into a fresh private folder), and each move is verified;
///  • a job is unloaded only after its plist has left the folder, so a failed or cancelled removal
///    leaves that job exactly as it was;
///  • one item failing never stops the others.
enum Remover {
    static func remove(_ items: [LaunchItem]) -> [RemovalIssue] {
        var issues: [RemovalIssue] = []
        var adminItems: [LaunchItem] = []

        for item in items {
            if let problem = validate(item) {
                issues.append(.init(path: item.url.path, reason: problem, partial: false)); continue
            }
            switch item.category {
            case .userAgents:
                // Trash first, then unload by label: if the file cannot be trashed, nothing changes.
                // Another file's job under the same Label is left alone.
                let unload = Scanner.labelOwner(of: item) == nil
                do {
                    try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                    if unload, let u = unloadAsUser(item) {
                        issues.append(.init(path: item.url.path, reason: u + MSG_TRASHED_STOPS_AT_LOGOUT, partial: true))
                    }
                } catch {
                    issues.append(.init(path: item.url.path,
                        reason: String(format: MSG_TRASH_FAILED_FORMAT, error.localizedDescription), partial: false))
                }
            case .systemAgents, .systemDaemons:
                adminItems.append(item)
            }
        }

        if !adminItems.isEmpty { issues += runAdminBatch(adminItems) }
        return issues
    }

    // MARK: - Guards

    static func validate(_ item: LaunchItem) -> String? {
        let url = item.url.standardizedFileURL
        guard url.deletingLastPathComponent().path == item.category.directory.standardizedFileURL.path else {
            return String(format: MSG_REFUSED_OUTSIDE_FOLDER, item.category.displayPath)
        }
        guard url.lastPathComponent.lowercased().hasSuffix(PLIST_SUFFIX), !url.lastPathComponent.contains(PATH_SEPARATOR) else {
            return MSG_REFUSED_NOT_PLIST
        }
        guard !item.isProtected else { return MSG_REFUSED_APPLE_JOB }
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return MSG_FILE_GONE }

        // Ordinary files, links and named pipes (a pipe cannot be read, but it can be removed).
        let kind = st.st_mode & S_IFMT
        guard kind == S_IFREG || kind == S_IFLNK || kind == S_IFIFO else {
            return MSG_REFUSED_NOT_REGULAR
        }
        return nil
    }

    // MARK: - User-level unload

    /// Unloads an agent from the user's GUI domain by its label (works after the plist is gone;
    /// agents need no root for this). Returns nil on success or if it was not loaded, else an explanation.
    private static func unloadAsUser(_ item: LaunchItem) -> String? {
        guard let label = item.label else { return nil }   // no Label → launchd cannot have loaded it
        let domain = item.category.launchDomain
        let r = Shell.run(TOOL_LAUNCHCTL, [LAUNCHCTL_BOOTOUT, String(format: SERVICE_TARGET_FORMAT, domain, label)])
        if r.status == 0 { return nil }
        // bootout reports errors for jobs that simply weren't loaded; check what launchd actually has.
        if !Scanner.isLoaded(label: label, domain: domain) { return nil }
        return String(format: MSG_UNLOAD_FAILED_FORMAT,
               String(format: MSG_USER_UNLOAD_DETAIL_FORMAT, String(r.status), r.output))
    }

    // MARK: - Root batch

    /// Root moves /Library plists out (and unloads daemons); agents are then unloaded as the user.
    private static func runAdminBatch(_ items: [LaunchItem]) -> [RemovalIssue] {
        var issues: [RemovalIssue] = []
        let fm = FileManager.default

        // Root moves each plist into a private, user-owned staging folder and hands ownership back
        // to the user; the app then trashes it through the normal Trash API (no ~/.Trash access needed).
        let staging = fm.homeDirectoryForCurrentUser
            .appendingPathComponent(STAGING_RELATIVE_PATH, isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: STAGING_PERMISSIONS])
        } catch {
            let msg = String(format: MSG_STAGING_FAILED_FORMAT, error.localizedDescription)
            return items.map { .init(path: $0.url.path, reason: msg, partial: false) }
        }

        // Asked while the files are still in place: these Labels belong to other files' jobs.
        let keepLoaded = Set(items.filter { Scanner.labelOwner(of: $0) != nil }.map(\.id))
        let (script, staged) = adminScript(for: items, staging: staging, keepLoaded: keepLoaded)
        let prompt = String(format: ADMIN_PROMPT_FORMAT, APP_NAME, String(items.count),
                            items.count == ADMIN_PROMPT_SINGULAR_COUNT ? "" : ADMIN_PROMPT_PLURAL_SUFFIX)
        let r = Shell.runAsAdmin(script, prompt: prompt)

        if r.status != 0 {
            rmdir(staging.path) // removes the folder only if it is empty
            let reason = Shell.wasCancelled(r)
                ? MSG_ADMIN_CANCELLED
                : String(format: MSG_ADMIN_FAILED_FORMAT, r.output)
            return items.map { .init(path: $0.url.path, reason: reason, partial: false) }
        }

        let messages = parseReport(r.stdout)

        for (i, item) in items.enumerated() {
            let moved = wasMoved(from: item.url.path, to: staged[i].path)
            guard moved else {
                // Not moved, so not unloaded either: the job is untouched.
                let why = messages[String(format: REPORT_KEY_FORMAT, String(i), REPORT_STEP_MOVE)]
                    .map { String(format: MSG_DETAIL_IN_PARENS_FORMAT, $0) } ?? ""
                issues.append(.init(path: item.url.path, reason: String(format: MSG_NOT_REMOVED_FORMAT, why), partial: false))
                continue
            }
            var unloadProblem: String?
            switch item.category {
            case .systemDaemons:
                if let msg = messages[String(format: REPORT_KEY_FORMAT, String(i), REPORT_STEP_UNLOAD)],
                   let label = item.label, Scanner.isLoaded(label: label, domain: LAUNCH_DOMAIN_SYSTEM) {
                    unloadProblem = String(format: MSG_UNLOAD_FAILED_FORMAT, msg)
                }
            case .systemAgents:
                if !keepLoaded.contains(item.id) { unloadProblem = unloadAsUser(item) }
            case .userAgents:
                break
            }
            let prefix = unloadProblem.map { $0 + MSG_JOINER } ?? ""
            do {
                var trashed: NSURL?
                try fm.trashItem(at: staged[i], resultingItemURL: &trashed)
                if let t = trashed as URL?, t.lastPathComponent != item.url.lastPathComponent {
                    // Give the trashed copy its original name back where possible (never overwrites).
                    try? fm.moveItem(at: t, to: t.deletingLastPathComponent().appendingPathComponent(item.url.lastPathComponent))
                }
                if let u = unloadProblem {
                    // Agents stop at logout, daemons only at restart.
                    let when = item.category == .systemDaemons ? MSG_TRASHED_STOPS_AT_RESTART : MSG_TRASHED_STOPS_AT_LOGOUT
                    issues.append(.init(path: item.url.path, reason: u + when, partial: true))
                }
            } catch {
                let msg = String(format: MSG_KEPT_IN_STAGING_FORMAT, error.localizedDescription, staged[i].path)
                issues.append(.init(path: item.url.path, reason: prefix + msg, partial: true))
            }
        }
        rmdir(staging.path) // removes the folder only if it is empty; anything kept stays put
        return issues
    }

    /// Plists left behind in the staging folder by a removal that was cut short (the app quit
    /// or crashed after root moved them out of their folder, before they reached the Trash).
    /// Only looks: nothing is moved or deleted here.
    static func stagingLeftovers() -> [URL] {
        let fm = FileManager.default
        let base = fm.homeDirectoryForCurrentUser.appendingPathComponent(STAGING_RELATIVE_PATH, isDirectory: true)
        let batches = (try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil, options: [])) ?? []
        return batches.flatMap { batch in
            (try? fm.contentsOfDirectory(at: batch, includingPropertiesForKeys: nil, options: [])) ?? []
        }
    }

    /// Finishes an interrupted removal: every plist left in the staging folder goes to the Trash
    /// (recoverable from there), under its original name, and the emptied batch folders are removed.
    /// Returns how many went to the Trash; any plist that cannot be moved stays in staging.
    static func trashStagingLeftovers() -> Int {
        let fm = FileManager.default
        var trashed = 0
        for file in stagingLeftovers() {
            do {
                var result: NSURL?
                try fm.trashItem(at: file, resultingItemURL: &result)   // a link is moved as a link, never followed
                trashed += 1
                // Staged names are "<index>-<original name>": give the original name back where possible.
                let original = file.lastPathComponent.replacingOccurrences(of: STAGED_INDEX_PREFIX_PATTERN, with: "", options: .regularExpression)
                if let t = result as URL?, t.lastPathComponent != original {
                    try? fm.moveItem(at: t, to: t.deletingLastPathComponent().appendingPathComponent(original))
                }
            } catch {
                // stays in staging; the next launch tries again
            }
            rmdir(file.deletingLastPathComponent().path)   // removes the batch folder only once it is empty
        }
        // Batch folders that were already empty (a removal cut short before anything was moved).
        let base = fm.homeDirectoryForCurrentUser.appendingPathComponent(STAGING_RELATIVE_PATH, isDirectory: true)
        for batch in (try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil, options: [])) ?? [] {
            rmdir(batch.path)   // only succeeds on an empty folder
        }
        return trashed
    }

    /// Does the path exist, looking at the entry itself? Unlike FileManager.fileExists this does not
    /// follow a symbolic link, so a link whose target is gone (a "dangling" link) still counts as there.
    static func existsWithoutFollowingLinks(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0
    }

    /// The entry left its folder and arrived at the staging path (works for links, even dangling ones).
    static func wasMoved(from source: String, to staged: String) -> Bool {
        !existsWithoutFollowingLinks(source) && existsWithoutFollowingLinks(staged)
    }

    /// The root shell script for a batch, and where each plist will be staged.
    /// Every path and label is single-quoted; the script never stops early and always
    /// exits 0, reporting each step on its own line instead.
    static func adminScript(for items: [LaunchItem], staging: URL,
                            keepLoaded: Set<String> = []) -> (script: String, staged: [URL]) {
        let owner = String(format: OWNER_FORMAT, String(getuid()), String(getgid()))
        var staged: [URL] = []
        var lines = [SCRIPT_PATH_EXPORT]
        for (i, item) in items.enumerated() {
            let dest = staging.appendingPathComponent(String(format: STAGED_NAME_FORMAT, String(i), item.url.lastPathComponent))
            staged.append(dest)
            let mv = String(format: SCRIPT_MOVE_FORMAT,
                            Shell.quote(item.url.path), Shell.quote(dest.path), owner, Shell.quote(dest.path))
            lines.append(report(mv, index: i, step: REPORT_STEP_MOVE))
            // Daemons are unloaded by label, after the move. No label → launchd cannot have loaded it.
            if item.category == .systemDaemons, !keepLoaded.contains(item.id), let label = item.label {
                let target = String(format: SERVICE_TARGET_FORMAT, LAUNCH_DOMAIN_SYSTEM, label)
                let cmd = [TOOL_LAUNCHCTL, LAUNCHCTL_BOOTOUT, target].map(Shell.quote).joined(separator: SCRIPT_ARG_SEPARATOR)
                lines.append(report(String(format: SCRIPT_IF_STAGED_FORMAT, Shell.quote(dest.path),
                     Shell.quote(dest.path), cmd), index: i, step: REPORT_STEP_UNLOAD))
            }
        }
        lines.append(SCRIPT_EXIT)
        return (lines.joined(separator: SCRIPT_LINE_SEPARATOR), staged)
    }

    /// The script's failed steps, keyed "index-step" → "exit-code: message".
    static func parseReport(_ output: String) -> [String: String] {
        var messages: [String: String] = [:]
        for line in output.split(separator: "\n") {
            let f = line.split(separator: REPORT_FIELD_SEPARATOR, omittingEmptySubsequences: false).map(String.init)
            guard f.count >= REPORT_FIELD_COUNT, f[REPORT_FIELD_MARKER] == REPORT_MARKER,
                  f[REPORT_FIELD_STATUS] != REPORT_STATUS_OK else { continue }
            let key = String(format: REPORT_KEY_FORMAT, f[REPORT_FIELD_INDEX], f[REPORT_FIELD_STEP])
            messages[key] = String(format: REPORT_MESSAGE_FORMAT, f[REPORT_FIELD_STATUS],
                                   f[REPORT_FIELD_MESSAGE].trimmingCharacters(in: .whitespaces))
        }
        return messages
    }

    /// Shell line that runs `cmd` and prints one machine-readable status line.
    private static func report(_ cmd: String, index: Int, step: String) -> String {
        String(format: SCRIPT_REPORT_FORMAT, cmd, String(index), step)
    }
}
