import Foundation

// MARK: - Constants

private let WORK_QUEUE_LABEL = "DaemonSlayer.work"
private let STATUS_SCANNING = "Scanning…"
private let STATUS_REMOVING = "Removing…"
/// Switching back to the app re-scans only if the last scan is at least this old.
/// (Launch and every removal always re-scan.)
private let REFRESH_MIN_INTERVAL_SECONDS: TimeInterval = 120

final class Store: ObservableObject {
    @Published private(set) var items: [Category: [LaunchItem]] = [:]
    /// false until the first complete scan has finished; the list shows a placeholder until then.
    @Published private(set) var hasLoaded = false
    @Published var selected: Set<String> = []
    @Published private(set) var isBusy = false
    @Published private(set) var status = ""
    /// true while a removal batch runs; quitting and closing are blocked meanwhile.
    @Published private(set) var isRemoving = false
    @Published var issues: [RemovalIssue] = []
    @Published var showIssues = false

    /// Serial: a scan and a removal never run at the same time, they queue up in order.
    private let queue = DispatchQueue(label: WORK_QUEUE_LABEL, qos: .userInitiated)
    /// Jobs queued or running on `queue`; the UI is "busy" while this is above zero.
    private var pendingJobs = 0
    private var lastScan: Date?

    var selectedItems: [LaunchItem] {
        Category.allCases.flatMap { items[$0] ?? [] }.filter { selected.contains($0.id) }
    }

    /// Full re-scan. Skipped if work is already queued (that work ends with a fresh scan anyway).
    func refresh() {
        guard pendingJobs == 0 else { return }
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
    static let busyStatusTexts = [STATUS_SCANNING, STATUS_REMOVING]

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

    /// Removes exactly the items the user confirmed. Never dropped: if a scan is still running
    /// it waits behind it on the serial queue.
    func remove(_ targets: [LaunchItem]) {
        guard !targets.isEmpty, !isRemoving else { return }
        isRemoving = true
        begin(status: STATUS_REMOVING)
        queue.async {
            let issues = Remover.remove(targets)
            let scanned = Scanner.scan()
            DispatchQueue.main.async {
                self.isRemoving = false
                self.selected = []
                self.finish(with: scanned)
                self.issues = issues
                self.showIssues = !issues.isEmpty
            }
        }
    }

    // MARK: - Private

    private func begin(status text: String) {
        pendingJobs += 1
        isBusy = true
        status = text
    }

    /// Replaces the whole list in one update, so it is populated all at once.
    private func finish(with scanned: [Category: [LaunchItem]]) {
        items = scanned
        lastScan = Date()
        let valid = Set(scanned.values.flatMap { $0 }.filter { !$0.isProtected }.map(\.id))
        selected = selected.intersection(valid)
        hasLoaded = true
        pendingJobs -= 1
        isBusy = pendingJobs > 0
        if !isBusy { status = "" }
    }

    private func selectableIDs(_ category: Category) -> [String] {
        (items[category] ?? []).filter { !$0.isProtected }.map(\.id)
    }
}
