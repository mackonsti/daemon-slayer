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

import AppKit

// MARK: - Constants

private let PLIST_FILE_SUFFIX = ".plist"
private let ABSOLUTE_PATH_PREFIX = "/"

// launchd plist keys
private let PLIST_KEY_LABEL = "Label"
private let PLIST_KEY_PROGRAM = "Program"
private let PLIST_KEY_PROGRAM_ARGUMENTS = "ProgramArguments"
private let PLIST_KEY_BUNDLE_PROGRAM = "BundleProgram"
private let PLIST_KEY_ASSOCIATED_BUNDLE_IDS = "AssociatedBundleIdentifiers"
private let PLIST_KEY_RUN_AT_LOAD = "RunAtLoad"
private let PLIST_KEY_KEEP_ALIVE = "KeepAlive"
private let PLIST_KEY_START_INTERVAL = "StartInterval"
private let PLIST_KEY_START_CALENDAR = "StartCalendarInterval"
private let PLIST_KEY_WATCH_PATHS = "WatchPaths"
private let PLIST_KEY_START_ON_MOUNT = "StartOnMount"
private let PLIST_KEY_MACH_SERVICES = "MachServices"

/// Where a bare ProgramArguments[0] (e.g. "open") is looked up.
private let EXECUTABLE_SEARCH_DIRECTORIES = ["/usr/bin", "/bin", "/usr/sbin", "/sbin", "/usr/local/bin"]

/// A plist is never opened unless it is an ordinary file of at most this size: opening a named pipe
/// would wait forever, and a huge file or an endless one (a link to /dev/zero) would exhaust memory.
private let PLIST_MAX_BYTES: Int64 = 10 * 1024 * 1024
private let BYTES_PER_MEGABYTE: Int64 = 1024 * 1024

/// Is the executable signed by Apple itself? (`anchor apple` cannot be satisfied by naming a certificate.)
private let CODESIGN_APPLE_ARGS = ["--verify", "-R=anchor apple"]
private let CODESIGN_SIGNER_ONLY_ARGS = ["--ignore-resources"]
private let CODESIGN_APPLE_TIMEOUT_SECONDS: TimeInterval = 10

private let PARSE_ERROR_DOMAIN = "DaemonSlayer"
private let PARSE_ERROR_CODE_NOT_DICTIONARY = 1

private let LAUNCHCTL_PRINT = "print"
private let LAUNCHCTL_TIMEOUT_SECONDS: TimeInterval = 5
private let LAUNCHCTL_SERVICE_PATH_FORMAT = "%@/%@"   // domain/label
private let LAUNCHCTL_KEY_PID = "pid"
private let LAUNCHCTL_KEY_PATH = "path"   // the file that the job was loaded from

/// `launchctl print-disabled <domain>` lists overrides as: "<label>" => disabled|enabled
/// (macOS 11 writes true|false instead).
private let LAUNCHCTL_PRINT_DISABLED = "print-disabled"
private let DISABLED_LINE_SEPARATOR = " => "
private let DISABLED_VALUES: Set<String> = ["disabled", "true"]
private let LABEL_QUOTE: Character = "\""

/// `launchctl print` writes top-level properties as "<TAB>key = value".
private let LAUNCHCTL_LINE_PREFIX = "\t"
private let LAUNCHCTL_LINE_SEPARATOR = " = "

private let BOOL_TEXT_YES = "Yes"
private let BOOL_TEXT_NO = "No"
private let VALUE_UNKNOWN = "?"
private let DICT_PAIR_FORMAT = "%@=%@"
private let LIST_SEPARATOR = ", "

private let SCHEDULE_EVERY_SECONDS_FORMAT = "Every %@ seconds"
private let SCHEDULE_CALENDAR = "Calendar schedule"
private let SCHEDULE_WATCH = "On path change"
private let SCHEDULE_MOUNT = "On volume mount"
private let SCHEDULE_ON_DEMAND = "On demand (Mach service)"

/// Reads the plist folders and asks launchd about each job.
enum Scanner {
    static func scan() -> [Category: [LaunchItem]] {
        var result: [Category: [LaunchItem]] = [:]
        for category in Category.allCases {
            result[category] = scan(category)
        }
        return result
    }

    static func scan(_ category: Category) -> [LaunchItem] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: category.directory.path) else { return [] }
        var items = names
            // Hidden (dot-named) plists are included on purpose: launchd loads them too.
            .filter { $0.lowercased().hasSuffix(PLIST_FILE_SUFFIX) }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .map { parse(category.directory.appendingPathComponent($0), category) }

        // Query launchd concurrently; one `launchctl print` per job.
        let snapshot = items
        var states = [RuntimeState](repeating: .unknown, count: items.count)
        var owners = [String?](repeating: nil, count: items.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: snapshot.count) { i in
            let (state, owner) = runtimeState(for: snapshot[i])
            lock.lock(); states[i] = state; owners[i] = owner; lock.unlock()
        }
        // One call per scan lists every job switched off with `launchctl disable`
        // (also what System Settings › Login Items does on macOS 13+).
        let disabled = disabledLabels(domain: category.launchDomain)

        // Names that claim to be Apple's: confirm the executable really is Apple-signed.
        // Only those items are checked (usually none), concurrently, about 0.03 seconds each.
        let claimed = items.indices.filter { items[$0].claimsApple }
        var impostors = [Bool](repeating: false, count: items.count)
        DispatchQueue.concurrentPerform(iterations: claimed.count) { n in
            let i = claimed[n]
            let fake = !isSignedByApple(items[i].program)
            lock.lock(); impostors[i] = fake; lock.unlock()
        }

        for i in items.indices {
            items[i].isAppleImpostor = impostors[i]
            items[i].state = states[i]
            items[i].labelOwner = owners[i]
            items[i].isDisabled = items[i].label.map(disabled.contains) ?? false
            items[i].binaryMissing = LaunchItem.isProgramMissing(items[i].program)
        }
        return items
    }

    /// Why this file must not be opened (not an ordinary file, or too large), or nil if it is fine.
    /// Follows links, because reading a link reads its target.
    private static func unreadableReason(_ url: URL) -> String? {
        var st = stat()
        guard stat(url.path, &st) == 0 else { return nil }   // missing target: the read reports it
        let kind: String?
        switch st.st_mode & S_IFMT {
        case S_IFREG: kind = nil
        case S_IFIFO: kind = FILE_KIND_PIPE
        case S_IFCHR, S_IFBLK: kind = FILE_KIND_DEVICE
        case S_IFSOCK: kind = FILE_KIND_SOCKET
        case S_IFDIR: kind = FILE_KIND_FOLDER
        default: kind = FILE_KIND_OTHER
        }
        if let kind = kind { return String(format: PARSE_ERROR_NOT_REGULAR_FORMAT, kind) }
        if Int64(st.st_size) > PLIST_MAX_BYTES {
            return String(format: PARSE_ERROR_TOO_LARGE_FORMAT, String(Int64(st.st_size) / BYTES_PER_MEGABYTE))
        }
        return nil
    }

    /// true if the program is verifiably signed by Apple. If the check itself cannot run
    /// (launch failure, timeout) it answers true, so an Apple-named job stays protected.
    static func isSignedByApple(_ program: String?) -> Bool {
        guard let p = program, p.hasPrefix(ABSOLUTE_PATH_PREFIX), FileManager.default.fileExists(atPath: p) else { return false }
        let r = appleSignatureTest(p)
        return r.status == 0 || r.status < 0
    }

    /// The test itself: status 0 only if the program is proven to be signed by Apple.
    /// signerOnly skips the files inside an app bundle: who signed it, not whether it is intact.
    static func appleSignatureTest(_ path: String, signerOnly: Bool = false) -> Shell.Result {
        let extra = signerOnly ? CODESIGN_SIGNER_ONLY_ARGS : []
        return Shell.run(TOOL_CODESIGN, CODESIGN_APPLE_ARGS + extra + [path], timeout: CODESIGN_APPLE_TIMEOUT_SECONDS)
    }

    static func parse(_ url: URL, _ category: Category) -> LaunchItem {
        if let why = unreadableReason(url) {
            return LaunchItem(url: url, category: category, label: nil, program: nil, arguments: [],
                        runAtLoad: nil, keepAlive: nil, schedule: nil, associatedBundleIDs: [],
                       parseError: why)
        }
        let dict: [String: Any]
        do {
            let data = try Data(contentsOf: url)
            guard let d = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                throw NSError(domain: PARSE_ERROR_DOMAIN, code: PARSE_ERROR_CODE_NOT_DICTIONARY,
                            userInfo: [NSLocalizedDescriptionKey: PARSE_ERROR_NOT_DICTIONARY])
            }
            dict = d
        } catch {
            return LaunchItem(url: url, category: category, label: nil, program: nil, arguments: [],
                        runAtLoad: nil, keepAlive: nil, schedule: nil, associatedBundleIDs: [],
                       parseError: String(format: PARSE_ERROR_FORMAT, error.localizedDescription))
        }

        let args = dict[PLIST_KEY_PROGRAM_ARGUMENTS] as? [String] ?? []
        let bundleIDs = dict[PLIST_KEY_ASSOCIATED_BUNDLE_IDS] as? [String]
            ?? (dict[PLIST_KEY_ASSOCIATED_BUNDLE_IDS] as? String).map { [$0] } ?? []

        var program = dict[PLIST_KEY_PROGRAM] as? String ?? args.first
        if program == nil, let rel = dict[PLIST_KEY_BUNDLE_PROGRAM] as? String {
            // SMAppService-style job: path is relative to the owning app bundle.
            for id in bundleIDs {
                if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    program = app.appendingPathComponent(rel).path
                    break
                }
            }
            if program == nil { program = rel }
        }
        if let p = program, !p.hasPrefix(ABSOLUTE_PATH_PREFIX) {
            for dir in EXECUTABLE_SEARCH_DIRECTORIES {
                let candidate = (dir as NSString).appendingPathComponent(p)
                if FileManager.default.isExecutableFile(atPath: candidate) { program = candidate; break }
            }
        }

        return LaunchItem(url: url, category: category,
                        label: dict[PLIST_KEY_LABEL] as? String,
                      program: program,
                    arguments: args,
                    runAtLoad: dict[PLIST_KEY_RUN_AT_LOAD] as? Bool,
                    keepAlive: describe(dict[PLIST_KEY_KEEP_ALIVE]),
                     schedule: scheduleText(dict),
          associatedBundleIDs: bundleIDs,
                   parseError: nil)
    }

    /// The state of this file's job, plus the other file that holds its Label, if one does
    /// (this file's job is then not loaded, whatever launchd says about the Label).
    static func runtimeState(for item: LaunchItem) -> (RuntimeState, labelOwner: String?) {
        // A plist without a Label (e.g. an empty <dict/> stub) can never be loaded by launchd.
        guard let label = item.label else { return (item.parseError == nil ? .notLoaded : .unknown, nil) }
        let r = printService(label: label, domain: item.category.launchDomain)
        guard r.status == 0 else { return (.notLoaded, nil) }
        if let other = otherFile(than: item.url, in: r.stdout) { return (.notLoaded, other) }
        if let pid = value(of: LAUNCHCTL_KEY_PID, in: r.stdout).flatMap(Int.init) { return (.running(pid: pid), nil) }
        return (.loaded, nil)
    }

    /// The other file launchd loaded this item's Label from, or nil: the Label is free,
    /// or its job comes from this very file. Ask before the file is moved away.
    static func labelOwner(of item: LaunchItem) -> String? {
        guard let label = item.label else { return nil }
        let r = printService(label: label, domain: item.category.launchDomain)
        return r.status == 0 ? otherFile(than: item.url, in: r.stdout) : nil
    }

    /// The "path" of a `launchctl print` output, if it is not `file` (links followed on both sides).
    static func otherFile(than file: URL, in printOutput: String) -> String? {
        guard let path = value(of: LAUNCHCTL_KEY_PATH, in: printOutput) else { return nil }
        func resolved(_ url: URL) -> String { url.resolvingSymlinksInPath().path.lowercased() }
        return resolved(URL(fileURLWithPath: path)) == resolved(file) ? nil : path
    }

    /// `launchctl print <domain>/<label>` — works unprivileged, even for the system domain.
    static func printService(label: String, domain: String) -> Shell.Result {
        Shell.run(TOOL_LAUNCHCTL, [LAUNCHCTL_PRINT, String(format: LAUNCHCTL_SERVICE_PATH_FORMAT, domain, label)],
                                                          timeout: LAUNCHCTL_TIMEOUT_SECONDS)
    }

    /// Labels launchd keeps disabled in this domain (they will not load until enabled again).
    static func disabledLabels(domain: String) -> Set<String> {
        let r = Shell.run(TOOL_LAUNCHCTL, [LAUNCHCTL_PRINT_DISABLED, domain], timeout: LAUNCHCTL_TIMEOUT_SECONDS)
        guard r.status == 0 else { return [] }
        var labels = Set<String>()
        for line in r.stdout.split(separator: "\n") {
            let parts = line.components(separatedBy: DISABLED_LINE_SEPARATOR)
            guard parts.count == 2,
                  DISABLED_VALUES.contains(parts[1].trimmingCharacters(in: .whitespaces)) else { continue }
            labels.insert(parts[0].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: String(LABEL_QUOTE))))
        }
        return labels
    }

    /// Is the job (still) known to launchd?
    static func isLoaded(label: String, domain: String) -> Bool {
        printService(label: label, domain: domain).status == 0
    }

    /// Reads a top-level "key = value" line from `launchctl print` output.
    static func value(of key: String, in text: String) -> String? {
        let prefix = LAUNCHCTL_LINE_PREFIX + key + LAUNCHCTL_LINE_SEPARATOR
        for line in text.split(separator: "\n") where line.hasPrefix(prefix) {
            return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    private static func describe(_ v: Any?) -> String? {
        switch v {
        case nil: return nil
        case let b as Bool: return b ? BOOL_TEXT_YES : BOOL_TEXT_NO
        case let d as [String: Any]:
            return d.keys.sorted()
                .map { k in String(format: DICT_PAIR_FORMAT, k, describe(d[k]) ?? VALUE_UNKNOWN) }
                .joined(separator: LIST_SEPARATOR)
        default: return String(describing: v!)
        }
    }

    private static func scheduleText(_ d: [String: Any]) -> String? {
        var parts: [String] = []
        if let s = d[PLIST_KEY_START_INTERVAL] as? Int { parts.append(String(format: SCHEDULE_EVERY_SECONDS_FORMAT, String(s))) }
        if d[PLIST_KEY_START_CALENDAR] != nil { parts.append(SCHEDULE_CALENDAR) }
        if d[PLIST_KEY_WATCH_PATHS] != nil { parts.append(SCHEDULE_WATCH) }
        if d[PLIST_KEY_START_ON_MOUNT] as? Bool == true { parts.append(SCHEDULE_MOUNT) }
        if d[PLIST_KEY_MACH_SERVICES] != nil { parts.append(SCHEDULE_ON_DEMAND) }
        return parts.isEmpty ? nil : parts.joined(separator: LIST_SEPARATOR)
    }
}
