import AppKit

// MARK: - Constants

private let PLIST_FILE_SUFFIX = ".plist"
private let ABSOLUTE_PATH_PREFIX = "/"

// launchd plist keys
private let PLIST_KEY_LABEL                 = "Label"
private let PLIST_KEY_PROGRAM               = "Program"
private let PLIST_KEY_PROGRAM_ARGUMENTS     = "ProgramArguments"
private let PLIST_KEY_BUNDLE_PROGRAM        = "BundleProgram"
private let PLIST_KEY_ASSOCIATED_BUNDLE_IDS = "AssociatedBundleIdentifiers"
private let PLIST_KEY_RUN_AT_LOAD           = "RunAtLoad"
private let PLIST_KEY_KEEP_ALIVE            = "KeepAlive"
private let PLIST_KEY_START_INTERVAL        = "StartInterval"
private let PLIST_KEY_START_CALENDAR        = "StartCalendarInterval"
private let PLIST_KEY_WATCH_PATHS           = "WatchPaths"
private let PLIST_KEY_START_ON_MOUNT        = "StartOnMount"
private let PLIST_KEY_MACH_SERVICES         = "MachServices"

/// Where a bare ProgramArguments[0] (e.g. "open") is looked up.
private let EXECUTABLE_SEARCH_DIRECTORIES = ["/usr/bin", "/bin", "/usr/sbin", "/sbin", "/usr/local/bin"]

private let PARSE_ERROR_DOMAIN = "DaemonSlayer"
private let PARSE_ERROR_CODE_NOT_DICTIONARY = 1
private let PARSE_ERROR_NOT_DICTIONARY = "Root object is not a dictionary"

private let LAUNCHCTL_PRINT = "print"
private let LAUNCHCTL_TIMEOUT_SECONDS: TimeInterval = 5
private let LAUNCHCTL_SERVICE_PATH_FORMAT = "%@/%@"  // domain/label
private let LAUNCHCTL_KEY_PID = "pid"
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

private let SCHEDULE_EVERY_SECONDS_FORMAT = "Every %@s"
private let SCHEDULE_CALENDAR  = "Calendar schedule"
private let SCHEDULE_WATCH     = "On path change"
private let SCHEDULE_MOUNT     = "On volume mount"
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
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: snapshot.count) { i in
            let state = runtimeState(for: snapshot[i])
            lock.lock(); states[i] = state; lock.unlock()
        }
        // One call per scan lists every job switched off with `launchctl disable`
        // (also what System Settings › Login Items does on macOS 13+).
        let disabled = disabledLabels(domain: category.launchDomain)
        for i in items.indices {
            items[i].state = states[i]
            items[i].isDisabled = items[i].label.map(disabled.contains) ?? false
            items[i].binaryMissing = LaunchItem.isProgramMissing(items[i].program)
        }
        return items
    }

    static func parse(_ url: URL, _ category: Category) -> LaunchItem {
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
                              parseError: error.localizedDescription)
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

    static func runtimeState(for item: LaunchItem) -> RuntimeState {
        // A plist without a Label (e.g. an empty <dict/> stub) can never be loaded by launchd.
        guard let label = item.label else { return item.parseError == nil ? .notLoaded : .unknown }
        let r = printService(label: label, domain: item.category.launchDomain)
        guard r.status == 0 else { return .notLoaded }
        if let pid = value(of: LAUNCHCTL_KEY_PID, in: r.stdout).flatMap(Int.init) { return .running(pid: pid) }
        return .loaded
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
