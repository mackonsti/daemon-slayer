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

private let WORK_QUEUE_LABEL = "DaemonSlayer.work"
private let LOGIN_API_QUEUE_LABEL = "DaemonSlayer.login.api"
private let LOGIN_SCRIPT_QUEUE_LABEL = "DaemonSlayer.login.script"

/// The way the login list is read at launch. false: native API; true: AppleScript
/// (The application menu switches it while the app runs).
private let LOGIN_USE_SCRIPT_BY_DEFAULT = false

/// Key of the saved menu choice in the app's preferences.
private let LOGIN_USE_SCRIPT_KEY = "UseAppleScriptForLoginItems"

private let STATUS_SCANNING  = "Scanning…"
private let STATUS_REMOVING  = "Removing…"
private let STATUS_ENABLING  = "Enabling…"
private let STATUS_DISABLING = "Disabling…"

/// Played when leftovers from an interrupted removal were moved to the Trash at launch: the first of
/// these Finder/Dock trash sounds that exists on this Mac (searched for by filename inside the CoreAudio
/// component, so it is found wherever this macOS version keeps it), in this order of preference.
private let STAGING_TRASHED_SOUND_FILES = ["move to trash.aif", "drag to trash.aif", "empty trash.aif"]
private let SYSTEM_SOUNDS_SEARCH_ROOT = "/System/Library/Components/CoreAudio.component"

/// Used if none of those files can be found: the name of a system sound
/// (the files in /System/Library/Sounds). Exact alternatives:
///   "Basso"  "Blow"  "Bottle"  "Frog"  "Funk"    "Glass"      "Hero"
///   "Morse"  "Ping"  "Pop"     "Purr"  "Sosumi"  "Submarine"  "Tink"
private let STAGING_TRASHED_FALLBACK_SOUND_NAME = "Sosumi"

/// Entries of the state filter menu beside the search field: the pre-defined state filters.
/// The order here is the order in the menu. "All" must stay first (it is the default).
private let FILTER_TITLE_ALL        = "All entries"
private let FILTER_TITLE_LOGIN      = "Login items"
private let FILTER_TITLE_RUNNING    = "Running jobs"
private let FILTER_TITLE_LOADED     = "Loaded (idle)"
private let FILTER_TITLE_NOT_LOADED = "Not loaded"
private let FILTER_TITLE_DISABLED   = "Disabled jobs"

/// Switching back to the app re-scans only if the last scan is at least this old.
/// (Launch and every removal always re-scan)
private let REFRESH_MIN_INTERVAL_SECONDS: TimeInterval = 120

/// A pre-defined filter, chosen from the menu beside the search field: everything, only the
/// login applications or jobs in one state. Combined with the search text: a row must match
/// both. Jobs of unknown state show only under .all (and .disabled, if they are disabled).
enum StateFilter: CaseIterable {
    case all, loginItems, running, loaded, notLoaded, disabled

    /// The menu draws a separator under these.
    var endsMenuGroup: Bool { self == .all || self == .loginItems }

    var title: String {
        switch self {
        case .all:        return FILTER_TITLE_ALL
        case .loginItems: return FILTER_TITLE_LOGIN
        case .running:    return FILTER_TITLE_RUNNING
        case .loaded:     return FILTER_TITLE_LOADED
        case .notLoaded:  return FILTER_TITLE_NOT_LOADED
        case .disabled:   return FILTER_TITLE_DISABLED
        }
    }

    func matches(_ item: LaunchItem) -> Bool {
        switch self {
        case .all:        return true
        case .loginItems: return false   // not a job state: no job matches
        case .running:    if case .running = item.state { return true } else { return false }
        case .loaded:     return item.state == .loaded
        case .notLoaded:  return item.state == .notLoaded
        case .disabled:   return item.isDisabled
        }
    }
}

final class Store: ObservableObject {
    /// Id of the "Login Applications" section in `collapsed` (Category ids start at 0).
    static let loginSectionID = -1

    @Published private(set) var items: [Category: [LaunchItem]] = [:]

    /// The "Open at Login" apps. Read off the job queue: with AppleScript, macOS
    /// first asks for permission and the job lists must not wait for the answer.
    @Published private(set) var loginItems: [LoginItem] = []
    @Published private(set) var loginLoaded = false
    @Published private(set) var loginError: String?

    /// false: the login list comes from the native API. true: from AppleScript (menu choice, saved).
    @Published var useScriptLoginItems = UserDefaults.standard.object(forKey: LOGIN_USE_SCRIPT_KEY) as? Bool
        ?? LOGIN_USE_SCRIPT_BY_DEFAULT { didSet {
            UserDefaults.standard.set(useScriptLoginItems, forKey: LOGIN_USE_SCRIPT_KEY)
            switchLoginSource() }
    }
    private var loginSource: LoginItemSource { LoginItems.source(useScript: useScriptLoginItems) }

    /// One queue per source, so an AppleScript call still waiting for an answer never holds up the API.
    private let loginAPIQueue = DispatchQueue(label: LOGIN_API_QUEUE_LABEL, qos: .userInitiated)
    private let loginScriptQueue = DispatchQueue(label: LOGIN_SCRIPT_QUEUE_LABEL, qos: .userInitiated)
    private var loginQueue: DispatchQueue { useScriptLoginItems ? loginScriptQueue : loginAPIQueue }

    /// Changes when the login section is filled anew; the list is then rebuilt and starts at the top.
    @Published private(set) var listGeneration = 0

    /// Tells loads apart, so an older, slower read never overwrites a newer one.
    private var loginLoadNumber = 0

    /// false until the first complete scan has finished; the list shows a placeholder until then.
    @Published private(set) var hasLoaded = false
    @Published var selected: Set<String> = []
    @Published private(set) var isBusy = false
    @Published private(set) var status = ""

    /// true while a removal or an enable/disable runs; quitting and closing are blocked meanwhile.
    @Published private(set) var isModifying = false
    @Published var issues: [RemovalIssue] = []

    /// The issues come from a Remove (false: from Enable/Disable).
    @Published private(set) var issuesFromRemoval = true

    /// A Remove where other selected items went through without any problem.
    @Published private(set) var othersSucceeded = false
    @Published var showIssues = false

    /// Jobs the user unlocked in this session (their ids). Never saved: a restart locks them again.
    private var unlockedIDs: Set<String> = []

    /// Search text; the list shows only jobs whose file name or label contains it (any case).
    /// Setting it also opens every collapsed section with matches, in the same update, so the
    /// list changes once per keystroke (two separate changes trip NSTableView's reentrancy warning).
    @Published var filter = "" { didSet { openSectionsWithMatches() } }

    /// State filter from the menu beside the search field; works together with the search text.
    @Published var stateFilter = StateFilter.all { didSet { openSectionsWithMatches() } }

    private func openSectionsWithMatches() {
        guard isFiltering else { return }
        var open = Set(Category.allCases.filter { !visibleItems($0).isEmpty }.map(\.id))
        if !visibleLoginItems.isEmpty { open.insert(Store.loginSectionID) }
        if !collapsed.isDisjoint(with: open) { collapsed.subtract(open) }
    }

    /// Sections the user has collapsed (Category ids).
    @Published var collapsed: Set<Int> = []

    /// The ⓘ bubble that was opened last, so Escape (DaemonSlayerApp.swift) can close it before it
    /// would quit the app. Deliberately not @Published and weak: opening a bubble must update
    /// only its own row, never the whole list, and a row that is gone leaves nothing behind.
    weak var openInfo: InfoModel?

    /// Serial: a scan and a removal never run at the same time, they queue up in order.
    private let queue = DispatchQueue(label: WORK_QUEUE_LABEL, qos: .userInitiated)

    /// Jobs queued or running on `queue`; the UI is "busy" while this is above zero.
    private var pendingJobs = 0
    private var lastScan: Date?

    /// The rows shown for a section, after the search text and the state filter.
    func visibleItems(_ category: Category) -> [LaunchItem] {
        var rows = items[category] ?? []
        if stateFilter != .all { rows = rows.filter(stateFilter.matches) }
        let term = filter.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else { return rows }
        return rows.filter { $0.fileName.localizedCaseInsensitiveContains(term)
                             || ($0.label?.localizedCaseInsensitiveContains(term) ?? false) }
    }

    /// Login apps have no launchd state, so their section shows only under "All entries"
    /// and "Login items"; the latter hides the job sections.
    var showsLoginSection: Bool { stateFilter == .all || stateFilter == .loginItems }
    var showsJobSections: Bool { stateFilter != .loginItems }

    var visibleLoginItems: [LoginItem] {
        guard showsLoginSection else { return [] }
        let term = filter.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else { return loginItems }
        return loginItems.filter { $0.fileName.localizedCaseInsensitiveContains(term)
                                   || $0.name.localizedCaseInsensitiveContains(term) }
    }

    var selectedLoginItems: [LoginItem] { loginItems.filter { selected.contains($0.id) } }

    var isFiltering: Bool { !filter.trimmingCharacters(in: .whitespaces).isEmpty || stateFilter != .all }

    var selectedItems: [LaunchItem] {
        Category.allCases.flatMap { items[$0] ?? [] }.filter { selected.contains($0.id) }
    }

    /// Full re-scan. Skipped if work is already queued (that work ends with a fresh scan anyway).
    func refresh() {
        guard pendingJobs == 0 else { return }
        loadLoginItems()
        begin(status: STATUS_SCANNING)
        queue.async {
            let scanned = Scanner.scan()
            DispatchQueue.main.async { self.finish(with: scanned) }
        }
    }

    /// Re-scan only if the list is older than REFRESH_MIN_INTERVAL_SECONDS (used when the app is re-activated).
    func refreshIfStale() {
        if let last = lastScan, Date().timeIntervalSince(last) < REFRESH_MIN_INTERVAL_SECONDS { return }
        refresh()
    }

    /// Every status text the bar can show while busy (used to size the bar).
    static let busyStatusTexts = [STATUS_SCANNING, STATUS_REMOVING, STATUS_ENABLING, STATUS_DISABLING]

    func toggle(_ item: LaunchItem) {
        guard !item.isProtected else { return }
        if selected.contains(item.id) { selected.remove(item.id) } else { selected.insert(item.id) }
    }

    func setAll(_ category: Category, _ on: Bool) {
        let ids = selectableIDs(category)
        if on { selected.formUnion(ids) } else { selected.subtract(ids) }
    }

    func allSelected(_ category: Category) -> Bool {
        let ids = selectableIDs(category)
        return !ids.isEmpty && ids.allSatisfy(selected.contains)
    }

    func toggle(_ item: LoginItem) {
        if selected.contains(item.id) { selected.remove(item.id) } else { selected.insert(item.id) }
    }

    func setAllLoginItems(_ on: Bool) {
        let ids = visibleLoginItems.map(\.id)
        if on { selected.formUnion(ids) } else { selected.subtract(ids) }
    }

    var allLoginItemsSelected: Bool {
        let ids = visibleLoginItems.map(\.id)
        return !ids.isEmpty && ids.allSatisfy(selected.contains)
    }

    /// Removes exactly the items the user confirmed. Never dropped:
    /// if a scan is still running it waits behind it on the serial queue.
    func remove(_ targets: [LaunchItem], loginItems logins: [LoginItem] = []) {
        guard !(targets.isEmpty && logins.isEmpty), !isModifying else { return }
        isModifying = true
        begin(status: STATUS_REMOVING)
        let source = loginSource, sourceQueue = loginQueue
        queue.async {
            // Login entries are handled on their source's queue, so never while it reads the list.
            let login = logins.isEmpty ? nil : sourceQueue.sync { source.remove(logins) }
            let issues = Remover.remove(targets) + (login?.issues ?? [])
            let scanned = Scanner.scan()
            DispatchQueue.main.async {
                self.isModifying = false
                self.selected = []
                self.finish(with: scanned)
                if let after = login?.after {
                    self.loginLoadNumber += 1   // a read that started earlier is out of date
                    self.show(after)
                }
                self.issues = issues
                self.issuesFromRemoval = true
                self.othersSucceeded = targets.count + logins.count > issues.count   // at most one issue per item
                self.showIssues = !issues.isEmpty
            }
        }
    }

    /// Lets the user remove / enable / disable one protected job that
    /// runs an interpreter (`canBeUnlocked`) for this session only.
    func unlock(_ item: LaunchItem) {
        guard item.canBeUnlocked, !isBusy else { return }
        unlockedIDs.insert(item.id)
        items = markingUnlocked(items)
    }

    /// Protects it again (and takes it out of the selection).
    func lock(_ item: LaunchItem) {
        guard !isBusy else { return }
        unlockedIDs.remove(item.id)
        selected.remove(item.id)
        items = markingUnlocked(items)
    }

    /// Enables or disables one job (right-click menu), then re-scans the whole list.
    func setEnabled(_ item: LaunchItem, _ on: Bool) {
        guard !isModifying, !item.isProtected else { return }
        isModifying = true
        begin(status: on ? STATUS_ENABLING : STATUS_DISABLING)
        queue.async {
            let issue = JobControl.set(item, enabled: on)
            let scanned = Scanner.scan()
            DispatchQueue.main.async {
                self.isModifying = false
                self.finish(with: scanned)
                self.issues = issue.map { [$0] } ?? []
                self.issuesFromRemoval = false
                self.othersSucceeded = false
                self.showIssues = issue != nil
            }
        }
    }

    // MARK: - Private

    /// Shows "Reading…" until the other source answers, so the old list is never taken for the new one.
    private func switchLoginSource() {
        selected.subtract(loginItems.map(\.id))
        loginItems = []
        loginError = nil
        loginLoaded = false
        listGeneration += 1
        loadLoginItems()
    }

    private func loadLoginItems() {
        loginLoadNumber += 1
        let thisLoad = loginLoadNumber
        let source = loginSource
        loginQueue.async {
            let listing = source.list()
            DispatchQueue.main.async {
                guard thisLoad == self.loginLoadNumber else { return }
                self.show(listing)
            }
        }
    }

    private func show(_ listing: LoginListing) {
        // Rows arriving at the top of a shown list would push it down: start it afresh instead.
        // (A Refresh of an already filled section keeps the scroll position)
        if loginItems.isEmpty && !listing.items.isEmpty { listGeneration += 1 }
        loginItems = listing.items
        loginError = listing.error
        loginLoaded = true
        // Drop ticks of entries that are gone; job ticks are pruned by finish(with:).
        let valid = Set(listing.items.map(\.id))
        let jobs = Set(items.values.flatMap { $0 }.map(\.id))
        selected = selected.filter { valid.contains($0) || jobs.contains($0) }
    }

    /// Moves any leftovers of an interrupted removal to the Trash and, if there were some, plays the
    /// Trash sound. (Files that cannot be moved simply stay, and are tried again at the next launch.)
    private func checkStagingLeftovers() {
        queue.async {
            guard Remover.trashStagingLeftovers() > 0 else { return }
            let path = Store.systemSoundPath(STAGING_TRASHED_SOUND_FILES)
            DispatchQueue.main.async {
                let sound = path.flatMap { NSSound(contentsOfFile: $0, byReference: true) }
                    ?? NSSound(named: STAGING_TRASHED_FALLBACK_SOUND_NAME)
                sound?.play()
            }
        }
    }

    /// Full path of the first of these system sound files that exists, in the order given,
    /// found by name anywhere inside the CoreAudio component (nil if this macOS has none of them).
    static func systemSoundPath(_ fileNames: [String]) -> String? {
        guard let walker = FileManager.default.enumerator(atPath: SYSTEM_SOUNDS_SEARCH_ROOT) else { return nil }
        var found: [String: String] = [:]
        for case let relative as String in walker {
            let name = (relative as NSString).lastPathComponent
            guard fileNames.contains(name), found[name] == nil else { continue }
            found[name] = (SYSTEM_SOUNDS_SEARCH_ROOT as NSString).appendingPathComponent(relative)
            if name == fileNames.first { break }   // the most preferred one: nothing better to look for
        }
        return fileNames.compactMap { found[$0] }.first
    }

    /// Sets `isUnlocked` on every item: only for ids the user unlocked, and only while the job
    /// still qualifies (if its plist changed into something else, it is protected again).
    private func markingUnlocked(_ all: [Category: [LaunchItem]]) -> [Category: [LaunchItem]] {
        all.mapValues { list in
            list.map { item in
                var marked = item
                marked.isUnlocked = unlockedIDs.contains(item.id) && item.canBeUnlocked
                return marked
            }
        }
    }

    private func begin(status text: String) {
        pendingJobs += 1
        isBusy = true
        status = text
    }

    /// Replaces the whole list in one update, so it is populated all at once.
    private func finish(with scanned: [Category: [LaunchItem]]) {
        items = markingUnlocked(scanned)
        lastScan = Date()
        let valid = Set(items.values.flatMap { $0 }.filter { !$0.isProtected }.map(\.id))
            .union(loginItems.map(\.id))
        selected = selected.intersection(valid)
        // *****************************************************************************************
        // *** STAGING LEFTOVERS CHECK, ACTIVE: at launch, right after the list first appears,   ***
        // *** any plist left in the staging folder by an interrupted removal goes to the Trash, ***
        // *** with a sound. To switch the feature off, comment out the ONE line below.          ***
        // *****************************************************************************************
        if !hasLoaded { checkStagingLeftovers() }
        // *****************************************************************************************
        hasLoaded = true
        pendingJobs -= 1
        isBusy = pendingJobs > 0
        if !isBusy { status = "" }
    }

    /// Select-all works on what is visible: with a search active, only the matching rows.
    private func selectableIDs(_ category: Category) -> [String] {
        visibleItems(category).filter { !$0.isProtected }.map(\.id)
    }
}
