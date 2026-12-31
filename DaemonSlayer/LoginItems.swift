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
import CoreServices

// MARK: - Constants

private let LOGIN_ID_PREFIX = "login:"   // keeps tick ids apart from the plist paths

/// An app anywhere else is marked with a warning (each ends with "/").
private let LOGIN_NORMAL_FOLDERS = ["/Applications/", "/System/Applications/", NSHomeDirectory() + "/Applications/"]
private let WARN_LOGIN_MISSING = "This application no longer exists."
private let WARN_LOGIN_LOCATION = "This application sits outside the typical Applications folders."

// The "Open at Login" list of System Settings can be reached in two ways (see LoginItemSource):
// the old LSSharedFileList API (default) and AppleScript through System Events (alternative).
private let APP_NAME_SUFFIX = ".app"
private let LOGIN_MSG_API_UNAVAILABLE = "The system provided no login items list. Try the alternative method in the application menu."

// AppleScript: the fields of one entry are separated by "unit separator", entries by "record separator",
// so any name (commas included) is read back exactly.
private let LOGIN_FIELD_SEPARATOR: Character = "\u{1F}"
private let LOGIN_RECORD_SEPARATOR: Character = "\u{1E}"
private let LOGIN_LIST_SCRIPT = """
tell application "System Events"
    set out to ""
    repeat with i from 1 to (count of login items)
        set entry to login item i
        set entryPath to ""
        try
            set entryPath to (path of entry) as text
        end try
        set out to out & (name of entry) & (character id 31) & entryPath & (character id 31) & ((hidden of entry) as text) & (character id 30)
    end repeat
    return out
end tell
"""

/// The value to delete by arrives as an argument, never as part of the script.
private let LOGIN_REMOVE_BY_PATH_SCRIPT = """
on run argv
    tell application "System Events" to delete (every login item whose path is (item 1 of argv))
end run
"""
private let LOGIN_REMOVE_BY_NAME_SCRIPT = """
on run argv
    tell application "System Events" to delete (every login item whose name is (item 1 of argv))
end run
"""

private let LOGIN_SCRIPT_FLAG = "-e"

/// Long, because the first call waits for the user to answer the macOS permission question.
private let LOGIN_TIMEOUT_SECONDS: TimeInterval = 120
private let LOGIN_ERROR_NOT_PERMITTED = "-1743"   // AppleScript "not authorised to send Apple events"
private let LOGIN_MSG_NOT_PERMITTED = "Cannot populate user login items. Your permission is required in System Settings → Privacy & Security → Automation → System Events"

/// "Connection is invalid", "application isn't running" and "timed out": System Events did not answer.
private let LOGIN_ERRORS_NO_ANSWER = ["-609", "-600", "-1712"]
private let LOGIN_MSG_NO_ANSWER = "System Events did not answer. Reply to any macOS permission question, then press Refresh."
private let LOGIN_MSG_LIST_FAILED = "Cannot read the list: %@"
private let LOGIN_MSG_STILL_LISTED = "It is still in the login items list."

/// One entry of System Settings → General → Login Items → "Open at Login".
struct LoginItem: Identifiable, Equatable {
    let name: String
    let path: String      // empty if the system cannot say
    let isHidden: Bool    // "start hidden" (older macOS versions)

    var id: String { LOGIN_ID_PREFIX + (path.isEmpty ? name : path) }

    /// The name shown in the list, extension included ("Sync.app").
    var fileName: String { path.isEmpty ? name : (path as NSString).lastPathComponent }

    var exists: Bool { !path.isEmpty && FileManager.default.fileExists(atPath: path) }

    var warnings: [String] {
        if !exists { return [WARN_LOGIN_MISSING] }
        return LOGIN_NORMAL_FOLDERS.contains(where: path.hasPrefix) ? [] : [WARN_LOGIN_LOCATION]
    }
}

// MARK: - Common to both sources

/// The list sorted by name, or a message saying why it cannot be read.
struct LoginListing {
    var items: [LoginItem] = []
    var error: String?

    init(items: [LoginItem]) {
        var seen = Set<String>()   // the list view needs every row id once
        self.items = items.filter { seen.insert($0.id).inserted }
            .sorted { $0.fileName.localizedStandardCompare($1.fileName) == .orderedAscending }
    }
    init(error: String) { self.error = error }
}

/// One way of reading and changing the login list. Neither touches the applications themselves.
protocol LoginItemSource {
    func list() -> LoginListing
    /// Takes one entry off the list; returns why it failed, or nil. Not yet verified.
    func delete(_ item: LoginItem) -> String?
}

extension LoginItemSource {
    /// Removes the entries, then reads the list once to be sure they are gone.
    func remove(_ targets: [LoginItem]) -> (issues: [RemovalIssue], after: LoginListing) {
        let failures = targets.map { delete($0) }
        let after = list()
        return (LoginItems.issues(targets, failures: failures, after: after), after)
    }
}

enum LoginItems: LoginAPIProviding {
    /// The native API, or AppleScript if the user chose the alternative.
    static func source(useScript: Bool) -> LoginItemSource {
        // Asked for through the protocol, so that the API's deprecation is not reported at every build.
        useScript ? ScriptLoginItems() : (LoginItems.self as LoginAPIProviding.Type).apiSource()
    }

    /// One issue for every entry that is still listed (or cannot be checked) after a removal.
    static func issues(_ targets: [LoginItem], failures: [String?], after: LoginListing) -> [RemovalIssue] {
        let remaining = Set(after.items.map(\.id))
        return zip(targets, failures).compactMap { item, failure in
            if after.error == nil && !remaining.contains(item.id) { return nil }
            return RemovalIssue(path: item.path.isEmpty ? item.name : item.path,
                              reason: after.error ?? failure ?? LOGIN_MSG_STILL_LISTED, partial: false)
        }
    }

    @available(macOS, deprecated: 10.11)
    static func apiSource() -> LoginItemSource { APILoginItems() }
}

private protocol LoginAPIProviding {
    static func apiSource() -> LoginItemSource
}

// MARK: - Source 1: LSSharedFileList (default)

/// Apple marks these calls "no longer supported" since 10.11, yet they work up to macOS 26
/// and need no permission. They are kept here, and only here.
@available(macOS, deprecated: 10.11)
private struct APILoginItems: LoginItemSource {
    private let resolveFlags = UInt32(kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes)

    func list() -> LoginListing {
        guard let entries = snapshot() else { return LoginListing(error: LOGIN_MSG_API_UNAVAILABLE) }
        return LoginListing(items: entries.items.map(loginItem))
    }

    func delete(_ item: LoginItem) -> String? {
        guard let entries = snapshot() else { return LOGIN_MSG_API_UNAVAILABLE }
        for entry in entries.items where loginItem(entry).id == item.id {
            let status = LSSharedFileListItemRemove(entries.list, entry)
            if status != noErr { return NSError(domain: NSOSStatusErrorDomain, code: Int(status)).localizedDescription }
        }
        return nil
    }

    private func snapshot() -> (list: LSSharedFileList, items: [LSSharedFileListItem])? {
        guard let list = LSSharedFileListCreate(nil, kLSSharedFileListSessionLoginItems.takeUnretainedValue(), nil)?
                  .takeRetainedValue() else { return nil }
        var seed: UInt32 = 0
        guard let items = LSSharedFileListCopySnapshot(list, &seed)?.takeRetainedValue() as? [LSSharedFileListItem]
        else { return nil }
        return (list, items)
    }

    private func loginItem(_ entry: LSSharedFileListItem) -> LoginItem {
        var name = LSSharedFileListItemCopyDisplayName(entry).takeRetainedValue() as String
        if name.hasSuffix(APP_NAME_SUFFIX) { name.removeLast(APP_NAME_SUFFIX.count) }   // as System Events names it
        let url = LSSharedFileListItemCopyResolvedURL(entry, resolveFlags, nil)?.takeRetainedValue() as URL?
        let hidden = LSSharedFileListItemCopyProperty(entry, kLSSharedFileListLoginItemHidden.takeUnretainedValue())?
            .takeRetainedValue() as? Bool
        return LoginItem(name: name, path: url?.path ?? "", isHidden: hidden ?? false)
    }
}

// MARK: - Source 2: AppleScript through System Events (alternative)

private struct ScriptLoginItems: LoginItemSource {
    func list() -> LoginListing {
        var r = run(LOGIN_LIST_SCRIPT)
        // A lost connection (System Events quit or restarted) usually works on a second try
        if noAnswer(r) { r = run(LOGIN_LIST_SCRIPT) }   // not after a time-out: that would double the wait
        guard r.status == 0 else {
            if r.stderr.contains(LOGIN_ERROR_NOT_PERMITTED) { return LoginListing(error: LOGIN_MSG_NOT_PERMITTED) }
            return LoginListing(error: r.timedOut || noAnswer(r) ? LOGIN_MSG_NO_ANSWER : String(format: LOGIN_MSG_LIST_FAILED, r.output))
        }
        return LoginListing(items: LoginItems.parse(r.stdout))
    }

    func delete(_ item: LoginItem) -> String? {
        let r = item.path.isEmpty ? run(LOGIN_REMOVE_BY_NAME_SCRIPT, item.name)
                                  : run(LOGIN_REMOVE_BY_PATH_SCRIPT, item.path)
        return r.status == 0 ? nil : r.output
    }

    private func noAnswer(_ r: Shell.Result) -> Bool {
        r.status != 0 && LOGIN_ERRORS_NO_ANSWER.contains { r.stderr.contains("(\($0))") }
    }

    private func run(_ script: String, _ argument: String? = nil) -> Shell.Result {
        Shell.run(TOOL_OSASCRIPT, [LOGIN_SCRIPT_FLAG, script] + (argument.map { [$0] } ?? []),
            timeout: LOGIN_TIMEOUT_SECONDS)
    }
}

extension LoginItems {
    /// Reads the output of LOGIN_LIST_SCRIPT.
    static func parse(_ output: String) -> [LoginItem] {
        output.split(separator: LOGIN_RECORD_SEPARATOR).compactMap { record in
            let fields = record.split(separator: LOGIN_FIELD_SEPARATOR, omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 3 else { return nil }    // e.g. the final newline
            return LoginItem(name: fields[0], path: fields[1], isHidden: fields[2] == "true")
        }
    }
}
