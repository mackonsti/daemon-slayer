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

import SwiftUI

// "Analyze Background Items": macOS's own "Allow in the Background" list (System Settings →
// General → Login Items), rebuilt from the text that `sfltool dumpbtm` prints (macOS 13+, as
// administrator). For information only: nothing is changed and the text is never saved.
//
// Everything for this window is in this file, with constant names no other file uses. Borrowed
// from the rest of the app: APP_NAME, InfoModel (ContentView.swift) noted in Store so that
// Escape closes the ⓘ bubble, and the administrator step (Shell.swift).
//
// The text is not a documented format. One record looks like this:
//
//   Records for UID 501 : F5A06A67-…
//    #3:
//                 UUID: AAA33D2F-457C-4DCC-A56C-CE0DE7477973
//                 Name: AdGuardLoginHelper
//       Developer Name: (null)
//      Team Identifier: TC3Q7MAJXF
//                 Type: login item (0x4)
//          Disposition: [enabled, allowed, visible, notified] (11)
//           Identifier: anchor apple generic and identifier "com.adguard.mac.adguard.loginhelper" and […]
//                  URL: Contents/Library/LoginItems/AdGuardLoginHelper.app
//           Generation: 3
//    Bundle Identifier: com.adguard.mac.adguard.loginhelper
//    Parent Identifier: identifier "com.adguard.mac.adguard" and anchor apple generic and certificate […]

// MARK: - Numerical values

// The window (a sheet over the main one): size when opened and the limits for resizing it
private let ITEMS_WIDTH: CGFloat = 460
private let ITEMS_HEIGHT: CGFloat = 510
private let ITEMS_MIN_WIDTH: CGFloat = 420
private let ITEMS_MIN_HEIGHT: CGFloat = 354
private let ITEMS_MAX_WIDTH: CGFloat = 820
private let ITEMS_MAX_HEIGHT: CGFloat = 760

private let HORIZONTAL_TEXT_SHIFT: CGFloat = 6           // moves the title and the legend to the right
private let ITEMS_BAR_PADDING: CGFloat = 10              // around the title and button bars
private let ITEMS_TITLE_SPACING: CGFloat = 8             // between title and subtitle, spinner and text

// Rows
private let ITEMS_DOT_OFF_OPACITY: Double = 0.4          // how faint the grey "switched off" dot is
private let ITEMS_DOT_SIZE: CGFloat = 8                  // diameter of a row's dot
private let ITEMS_ROW_SPACING: CGFloat = 8               // between the dot, name, icon and subtitle of a row
private let ITEMS_ROW_TRAILING_MIN_SPACER: CGFloat = 8   // smallest gap before the ⓘ button
private let ITEMS_ROW_VERTICAL_PADDING: CGFloat = 1      // above and below each row

private let ALL_USERS_UID = -2                           // the dump's section for items that affect all users

// Legend at the bottom left (copies of the main window's values)
private let ITEMS_LEGEND_DOT_POINT_SIZE: CGFloat = 8     // same visual size as the row dots

// The ⓘ bubble
private let ITEMS_INFO_KEY_PADDING: CGFloat = 20         // added to the longest label's width
private let ITEMS_INFO_MAX_HEIGHT: CGFloat = 600         // a taller bubble scrolls
private let ITEMS_INFO_PADDING: CGFloat = 14             // around the bubble's contents
private let ITEMS_INFO_SCROLL_MARGIN: CGFloat = 4        // above and below a scrolling bubble
private let ITEMS_INFO_SPACING: CGFloat = 8              // between lines, and between a label and its value
private let ITEMS_INFO_WIDTH: CGFloat = 460              // width of the bubble

private let ITEMS_INFO_SEPARATOR_HEIGHT: CGFloat = 1     // thickness of the line between items
private let ITEMS_INFO_SEPARATOR_OPACITY: Double = 0.4   // of the grey label colour: higher is brighter

// The Close button (copy of the main window's value)
private let ITEMS_BUTTON_EXTRA_LABEL_WIDTH: CGFloat = 16 // room added to the widest button title

// MARK: - Texts

private let ITEMS_BUTTON_CLOSE = "Close"
private let ITEMS_BUTTON_WIDTH_SAMPLE = "Remove"   // the main window sizes its buttons by this title
private let ITEMS_HELP_ALLOWED = "Allowed in the background"
private let ITEMS_HELP_NOT_ALLOWED = "Switched off in System Settings"   // dot and 🚫 tooltip
private let ITEMS_PROMPT_FORMAT = "%@ needs an administrator password to read the list of background items."
private let ITEMS_SUBTITLE = "Allowed in the Background"
private let ITEMS_TITLE = "Background Items"
private let ITEMS_TITLE_COUNT_FORMAT = "%@ (%@)"   // title, number of rows
private let TEXT_CANNOT_READ = "The list could not be read: this version of macOS may print it differently."
private let TEXT_COMMAND_FAILED = "The list could not be read.\n%@"   // error from macOS
private let TEXT_ITEMS_LOADING = "Reading the list from macOS…"
private let TEXT_NO_BACKGROUND_ITEMS = "No background items"

private let SUBTITLE_FOR_ALL_FORMAT = "%@ items affect all users"
private let SUBTITLE_ITEMS_FORMAT = "%@ items"
private let SUBTITLE_JOIN_FORMAT = "%@: %@"
private let SUBTITLE_ONE_FOR_ALL = "1 item affects all users"
private let SUBTITLE_ONE_ITEM = "1 item"
private let SUBTITLE_UNIDENTIFIED = "Item from unidentified developer"

// Legend at the bottom left
private let ITEMS_LEGEND_ALLOWED = "Allowed"
private let ITEMS_LEGEND_DOT_SYMBOL = "circle.fill"
private let ITEMS_LEGEND_DOT_TEXT_GAP = " "   // between a dot and its word
private let ITEMS_LEGEND_HELP = "• Allowed: may run in the background.\n• Switched off: turned off in System Settings."
private let ITEMS_LEGEND_ITEM_GAP = "    "    // between the two entries
private let ITEMS_LEGEND_OFF = "Switched off"

// The ⓘ bubble
private let ITEMS_BUTTON_REVEAL = "Reveal in Finder"
private let ITEMS_HELP_INFO = "Show details"
private let ITEMS_INFO_AFFECTS = "Affects"
private let ITEMS_INFO_ALL_USERS = "All users"
private let ITEMS_INFO_ALLOWED = "Allowed"
private let ITEMS_INFO_DEVELOPER = "Developer"
private let ITEMS_INFO_EXECUTABLE = "Executable"
private let ITEMS_INFO_FILE = "File"
private let ITEMS_INFO_ITEM = "Item"
private let ITEMS_INFO_NO = "No"
private let ITEMS_INFO_TEAM_ID = "Team ID"
private let ITEMS_INFO_THIS_USER = "Your account"
private let ITEMS_INFO_TYPE = "Type"
private let ITEMS_INFO_YES = "Yes"

// MARK: - What the dump contains (compared in lower case, after trimming)

private let DUMP_SECTION_PREFIX = "records for uid "
private let DUMP_RECORD_PREFIX = "#"    // a record starts with a line like "#12:"
private let DUMP_RECORD_SUFFIX = ":"
private let DUMP_FIELD_SEPARATOR: Character = ":"
private let DUMP_NULL = "(null)"

private let FIELD_NAME = "name"
private let FIELD_DEVELOPER_NAME = "developer name"
private let FIELD_TEAM_ID = "team identifier"
private let FIELD_TYPE = "type"
private let FIELD_DISPOSITION = "disposition"
private let FIELD_IDENTIFIER = "identifier"
private let FIELD_URL = "url"
private let FIELD_EXECUTABLE = "executable path"
private let FIELD_PARENT = "parent identifier"

private let DISPOSITION_ALLOWED = "allowed"
private let DISPOSITION_CLOSE: Character = "]"
private let DISPOSITION_DISALLOWED = "disallowed"
private let DISPOSITION_OPEN: Character = "["    // "[enabled, allowed, visible, notified] (11)"
private let DISPOSITION_SEPARATOR: Character = ","

/// A record without one of these lines means the text is not what we know.
private let REQUIRED_FIELDS = [FIELD_NAME, FIELD_TYPE, FIELD_DISPOSITION, FIELD_IDENTIFIER]

/// Record types that only head a row. Every other type is an item.
private let OWNER_TYPES: Set<String> = ["app", "developer", "curated developer"]
private let TYPE_CODE_MARKER = " ("    // "legacy daemon (0x10010)"

// MARK: - Command

private let DUMP_COMMAND = "/usr/bin/sfltool dumpbtm"
private let FILE_URL_PREFIX = "file://"
private let ITEMS_PATH_PREFIX = "/"
private let ITEMS_QUEUE_LABEL = "DaemonSlayer.background"
private let ITEMS_SYMBOL_INFO = "info.circle"
private let ITEMS_SYMBOL_OFF = "nosign"

// MARK: - Model

/// One `#n:` block of the dump. nil: the line is absent or reads "(null)".
struct BackgroundRecord {
    let uid: Int
    let name: String?
    let developerName: String?
    let teamID: String?
    let type: String    // lower case, without its code: "legacy daemon"
    let isAllowed: Bool
    let identifier: String
    let url: String?
    let executablePath: String?
    let parentIdentifier: String?

    var isOwner: Bool { OWNER_TYPES.contains(type) }
}

/// One row, as System Settings shows it: an application or developer with its items,
/// or a single item without one (usually of an unidentified developer).
struct BackgroundRow: Identifiable {
    let id: String
    let name: String
    let owner: BackgroundRecord?    // nil: the item stands on its own
    var items: [BackgroundRecord]

    var isAllowed: Bool { items.contains { $0.isAllowed } }

    var subtitle: String {
        guard owner != nil || items.contains(where: { $0.developerName != nil }) else { return SUBTITLE_UNIDENTIFIED }
        let count = items.count == 1 ? SUBTITLE_ONE_ITEM : String(format: SUBTITLE_ITEMS_FORMAT, String(items.count))
        let shared = items.filter { $0.uid == ALL_USERS_UID }.count
        if shared == 0 { return count }
        let forAll = shared == 1 ? SUBTITLE_ONE_FOR_ALL : String(format: SUBTITLE_FOR_ALL_FORMAT, String(shared))
        // When every item is shared, the count alone would only be repeated.
        return shared == items.count ? forAll : String(format: SUBTITLE_JOIN_FORMAT, count, forAll)
    }

    /// The item's file. A path inside an application is completed with the owner's location.
    func path(of item: BackgroundRecord) -> String? {
        guard let text = item.url else { return nil }
        if let path = BackgroundRow.filePath(text) { return path }
        guard let base = owner?.url.flatMap(BackgroundRow.filePath) else { return text }
        return (base as NSString).appendingPathComponent(text.removingPercentEncoding ?? text)
    }

    /// What "Reveal in Finder" shows: the application, else the first item's file.
    var revealURL: URL? {
        let path = owner?.url.flatMap(BackgroundRow.filePath) ?? items.lazy.compactMap { self.path(of: $0) }.first
        return path.flatMap { $0.hasPrefix(ITEMS_PATH_PREFIX) ? URL(fileURLWithPath: $0) : nil }
    }

    private static func filePath(_ text: String) -> String? {
        if text.hasPrefix(FILE_URL_PREFIX) { return URL(string: text)?.path }
        return text.hasPrefix(ITEMS_PATH_PREFIX) ? text : nil
    }

    /// What the ⓘ bubble lists: one group of (label, value) lines per item.
    var details: [[(String, String)]] {
        items.enumerated().map { index, item in
            var lines: [(String, String)] = []
            let number = items.count == 1 ? ITEMS_INFO_ITEM : "\(ITEMS_INFO_ITEM) \(index + 1)"
            lines.append((number, item.name ?? item.identifier))
            lines.append((ITEMS_INFO_TYPE, item.type))
            lines.append((ITEMS_INFO_ALLOWED, item.isAllowed ? ITEMS_INFO_YES : ITEMS_INFO_NO))
            lines.append((ITEMS_INFO_AFFECTS, item.uid == ALL_USERS_UID ? ITEMS_INFO_ALL_USERS : ITEMS_INFO_THIS_USER))
            if let file = path(of: item) { lines.append((ITEMS_INFO_FILE, file)) }
            if let program = item.executablePath { lines.append((ITEMS_INFO_EXECUTABLE, program)) }
            if let developer = item.developerName { lines.append((ITEMS_INFO_DEVELOPER, developer)) }
            if let team = item.teamID { lines.append((ITEMS_INFO_TEAM_ID, team)) }
            return lines
        }
    }
}

// MARK: - Parsing

enum BackgroundItems {
    /// The rows for `userID`, or nil if the text is not in the expected form
    /// (better no list than a partial one).
    static func parse(_ dump: String, userID: Int) -> [BackgroundRow]? {
        var records: [BackgroundRecord] = []
        var fields: [String: String]?       // the record being read
        var section: Int?                   // UID of the section being read
        var sawOurSection = false
        var failed = false

        func finishRecord() {
            guard let read = fields, let uid = section else { return }
            fields = nil
            guard uid == userID || uid == ALL_USERS_UID else { return }   // other accounts and root
            if let record = record(read, uid: uid) { records.append(record) } else { failed = true }
        }

        // Any kind of line ending: AppleScript may hand back returns instead of newlines.
        for raw in dump.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let lower = line.lowercased()
            if lower.hasPrefix(DUMP_SECTION_PREFIX) {
                finishRecord()
                section = lower.dropFirst(DUMP_SECTION_PREFIX.count).split(separator: " ").first.flatMap { Int($0) }
                if section == userID || section == ALL_USERS_UID { sawOurSection = true }
            } else if isRecordStart(line) {
                finishRecord()
                fields = [:]
            } else if fields != nil, let colon = line.firstIndex(of: DUMP_FIELD_SEPARATOR) {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                // Twice in one record: the next record's first line was not recognised.
                if key == FIELD_DISPOSITION && fields?[key] != nil { failed = true }
                fields?[key] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            } else if section != nil && lower.hasPrefix(FIELD_DISPOSITION + String(DUMP_FIELD_SEPARATOR)) {
                failed = true   // a field outside any record: records no longer start as expected
            }
        }
        finishRecord()

        guard sawOurSection, !failed else { return nil }
        return rows(from: records)
    }

    /// "#12:" alone on its line. ("#1: name" is an entry of an owner's list of items.)
    private static func isRecordStart(_ line: String) -> Bool {
        line.hasPrefix(DUMP_RECORD_PREFIX) && line.hasSuffix(DUMP_RECORD_SUFFIX)
            && Int(line.dropFirst(DUMP_RECORD_PREFIX.count).dropLast(DUMP_RECORD_SUFFIX.count)) != nil
    }

    private static func record(_ fields: [String: String], uid: Int) -> BackgroundRecord? {
        guard REQUIRED_FIELDS.allSatisfy({ fields[$0] != nil }) else { return nil }
        func value(_ key: String) -> String? {
            fields[key].flatMap { $0.isEmpty || $0.lowercased() == DUMP_NULL ? nil : $0 }
        }
        guard let type = value(FIELD_TYPE), let identifier = value(FIELD_IDENTIFIER),
              let disposition = value(FIELD_DISPOSITION), let allowed = isAllowed(disposition) else { return nil }
        let typeName = type.components(separatedBy: TYPE_CODE_MARKER)[0].lowercased()
        return BackgroundRecord(uid: uid, name: value(FIELD_NAME), developerName: value(FIELD_DEVELOPER_NAME),
                             teamID: value(FIELD_TEAM_ID), type: typeName, isAllowed: allowed,
                         identifier: identifier, url: value(FIELD_URL),
                     executablePath: value(FIELD_EXECUTABLE), parentIdentifier: value(FIELD_PARENT))
    }

    /// The switch in System Settings; nil if the line says neither.
    private static func isAllowed(_ disposition: String) -> Bool? {
        let words = disposition.lowercased()
            .drop { $0 != DISPOSITION_OPEN }.dropFirst()
            .prefix { $0 != DISPOSITION_CLOSE }
            .split(separator: DISPOSITION_SEPARATOR)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        if words.contains(DISPOSITION_DISALLOWED) { return false }
        return words.contains(DISPOSITION_ALLOWED) ? true : nil
    }

    /// Items grouped under their owner record (found by section and "parent identifier").
    /// The same owner in both sections makes one row; a developer and an application with
    /// the same name stay two rows. Owners without items are not shown.
    private static func rows(from records: [BackgroundRecord]) -> [BackgroundRow] {
        func key(_ uid: Int, _ identifier: String) -> String { "\(uid) \(identifier)" }
        let owners = Dictionary(records.filter { $0.isOwner }.map { (key($0.uid, $0.identifier), $0) },
                        uniquingKeysWith: { first, _ in first })
        var rows: [String: BackgroundRow] = [:]
        for (index, item) in records.enumerated() where !item.isOwner {
            let owner = item.parentIdentifier.flatMap { owners[key(item.uid, $0)] }
            if let owner = owner, let name = owner.name {
                let id = "\(owner.type) \(owner.identifier)"
                var row = rows[id] ?? BackgroundRow(id: id, name: name, owner: owner, items: [])
                row.items.append(item)
                rows[id] = row
            } else {
                let id = String(index)
                rows[id] = BackgroundRow(id: id, name: item.name ?? item.identifier, owner: nil, items: [item])
            }
        }
        return rows.values.sorted {
            let byName = $0.name.localizedCaseInsensitiveCompare($1.name)
            return byName == .orderedSame ? $0.id < $1.id : byName == .orderedAscending
        }
    }
}

// MARK: - Window

/// What the window shows. It is also the window's delegate, to hold it within its size limits.
private final class BackgroundItemsModel: NSObject, ObservableObject, NSWindowDelegate {
    /// nil while the list is being read.
    @Published private(set) var rows: [BackgroundRow]?
    @Published private(set) var failure: String?

    /// Asks for the password and reads the list. `cancelled` runs if the user presses Cancel.
    func read(cancelled: @escaping () -> Void) {
        let prompt = String(format: ITEMS_PROMPT_FORMAT, APP_NAME)
        BackgroundItemsSheet.isReading = true
        DispatchQueue(label: ITEMS_QUEUE_LABEL, qos: .userInitiated).async {
            let result = Shell.runAsAdmin(DUMP_COMMAND, prompt: prompt)
            let rows = result.status == 0 ? BackgroundItems.parse(result.stdout, userID: Int(getuid())) : nil
            DispatchQueue.main.async {
                BackgroundItemsSheet.isReading = false
                if Shell.wasCancelled(result) { cancelled() }
                else if result.status != 0 { self.failure = String(format: TEXT_COMMAND_FAILED, result.output) }
                else if let rows = rows { self.rows = rows }
                else { self.failure = TEXT_CANNOT_READ }
            }
        }
    }

    /// Holds a resize within the limits. (The window's own contentMinSize / contentMaxSize are
    /// cleared by its SwiftUI content, so they are not used.)
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        func frame(_ width: CGFloat, _ height: CGFloat) -> NSSize {
            sender.frameRect(forContentRect: NSRect(x: 0, y: 0, width: width, height: height)).size
        }
        let low = frame(ITEMS_MIN_WIDTH, ITEMS_MIN_HEIGHT), high = frame(ITEMS_MAX_WIDTH, ITEMS_MAX_HEIGHT)
        return NSSize(width: min(max(frameSize.width, low.width), high.width),
                     height: min(max(frameSize.height, low.height), high.height))
    }
}

enum BackgroundItemsSheet {
    /// true until the password dialog is answered and the list is read. Meanwhile Close and
    /// Quit are greyed, so nothing else can ask for the password and no dialog is left behind.
    fileprivate(set) static var isReading = false

    /// Slides the window down over `parent` and reads the list anew.
    static func show(over parent: NSWindow, store: Store) {
        guard parent.attachedSheet == nil, !isReading else { return }
        let model = BackgroundItemsModel()
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: ITEMS_WIDTH, height: ITEMS_HEIGHT),
                               styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        sheet.preventsApplicationTerminationWhenModal = false   // ⌘Q quits once the list is read
        let close = { [weak parent, weak sheet] in
            if let parent = parent, let sheet = sheet, sheet.sheetParent === parent { parent.endSheet(sheet) }
        }
        let hosting = NSHostingView(rootView: BackgroundItemsView(model: model, store: store, close: close))
        if #available(macOS 13.0, *) { hosting.sizingOptions = [] }   // the limits above are enough
        sheet.contentView = hosting
        sheet.delegate = model    // not retained by the window; the view keeps the model alive
        parent.beginSheet(sheet, completionHandler: nil)
        model.read(cancelled: close)
    }
}

private func dotColor(allowed: Bool) -> Color {
    allowed ? .green : Color.secondary.opacity(ITEMS_DOT_OFF_OPACITY)
}

/// What the two dot colours mean, in the style of the main window's legend.
private struct BackgroundItemsLegend: View {
    var body: some View {
        (entry(true, ITEMS_LEGEND_ALLOWED) + Text(ITEMS_LEGEND_ITEM_GAP) + entry(false, ITEMS_LEGEND_OFF))
            .font(.caption)
            .foregroundColor(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .help(ITEMS_LEGEND_HELP)
    }

    private func entry(_ allowed: Bool, _ word: String) -> Text {
        Text(Image(systemName: ITEMS_LEGEND_DOT_SYMBOL))
            .font(.system(size: ITEMS_LEGEND_DOT_POINT_SIZE))
            .foregroundColor(dotColor(allowed: allowed))
        + Text(ITEMS_LEGEND_DOT_TEXT_GAP + word)
    }
}

/// A plain list: nothing to tick or change.
private struct BackgroundItemsView: View {
    @ObservedObject var model: BackgroundItemsModel
    let store: Store
    let close: () -> Void

    /// The same label width as the main window's Remove and Close buttons.
    private static let buttonLabelWidth: CGFloat = {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let widest = [ITEMS_BUTTON_WIDTH_SAMPLE, ITEMS_BUTTON_CLOSE]
            .map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return ceil(widest + ITEMS_BUTTON_EXTRA_LABEL_WIDTH)
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: ITEMS_TITLE_SPACING) {
                Text(model.rows.map { String(format: ITEMS_TITLE_COUNT_FORMAT, ITEMS_TITLE, String($0.count)) }
                     ?? ITEMS_TITLE)
                    .font(.headline)
                Text(ITEMS_SUBTITLE).font(.caption).foregroundColor(.secondary)
                Spacer()
            }
            .padding(ITEMS_BAR_PADDING)
            .padding(.leading, HORIZONTAL_TEXT_SHIFT)

            // Edge to edge, in the main window's list style: the rows line up the same way.
            if let rows = model.rows, !rows.isEmpty {
                List(rows) { BackgroundItemRow(row: $0, store: store) }
                    .listStyle(InsetListStyle())
            } else {
                HStack(spacing: ITEMS_TITLE_SPACING) {
                    if model.rows == nil && model.failure == nil { ProgressView().controlSize(.small) }
                    Text(model.failure ?? (model.rows == nil ? TEXT_ITEMS_LOADING : TEXT_NO_BACKGROUND_ITEMS))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(ITEMS_BAR_PADDING)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()
            HStack {
                BackgroundItemsLegend()
                    .padding(.leading, HORIZONTAL_TEXT_SHIFT)
                Spacer()
                Button(action: close) { Text(ITEMS_BUTTON_CLOSE).frame(width: Self.buttonLabelWidth) }
                    .keyboardShortcut(.cancelAction)
                    .fixedSize()
                    .disabled(model.rows == nil && model.failure == nil)   // answer the dialog first
            }
            .padding(ITEMS_BAR_PADDING)
        }
        .frame(minWidth: ITEMS_MIN_WIDTH, maxWidth: .infinity,
              minHeight: ITEMS_MIN_HEIGHT, maxHeight: .infinity)
    }
}

private struct BackgroundItemRow: View {
    let row: BackgroundRow
    let store: Store

    var body: some View {
        HStack(spacing: ITEMS_ROW_SPACING) {
            Circle()
                .fill(dotColor(allowed: row.isAllowed))
                .frame(width: ITEMS_DOT_SIZE, height: ITEMS_DOT_SIZE)
                .help(row.isAllowed ? ITEMS_HELP_ALLOWED : ITEMS_HELP_NOT_ALLOWED)

            Text(row.name)
                .lineLimit(1)
                .truncationMode(.middle)

            if !row.isAllowed {
                Image(systemName: ITEMS_SYMBOL_OFF).foregroundColor(.red).help(ITEMS_HELP_NOT_ALLOWED)
            }

            Text(row.subtitle)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(-1)   // gives way to the name

            Spacer(minLength: ITEMS_ROW_TRAILING_MIN_SPACER)
            BackgroundInfoButton(row: row, store: store)
        }
        .padding(.vertical, ITEMS_ROW_VERTICAL_PADDING)
    }
}

/// The ⓘ button at the end of a row, with its bubble.
private struct BackgroundInfoButton: View {
    let row: BackgroundRow
    let store: Store

    @StateObject private var info = InfoModel()   // only for open / closed, so Escape finds it
    @State private var height: CGFloat = 0

    var body: some View {
        Button {
            height = NSHostingView(rootView: bubble).fittingSize.height
            store.openInfo = info   // Escape closes the bubble first
            info.isShown = true
        } label: {
            Image(systemName: ITEMS_SYMBOL_INFO)
        }
        .buttonStyle(BorderlessButtonStyle())
        .help(ITEMS_HELP_INFO)
        .accessibilityLabel(Text(ITEMS_HELP_INFO))
        .popover(isPresented: isShown, arrowEdge: .trailing) {
            if height > ITEMS_INFO_MAX_HEIGHT {
                // The margin is outside the scroll area, so text never touches the bubble's edge.
                ScrollView { bubble }
                    .frame(height: ITEMS_INFO_MAX_HEIGHT)
                    .padding(.vertical, ITEMS_INFO_SCROLL_MARGIN)
            } else {
                bubble
            }
        }
    }

    private var bubble: BackgroundBubble { BackgroundBubble(title: row.name, url: row.revealURL, groups: row.details) }

    /// Writes that change nothing are dropped: publishing while SwiftUI redraws is not allowed.
    private var isShown: Binding<Bool> {
        Binding(get: { info.isShown },
                set: { if info.isShown != $0 { info.isShown = $0 } })
    }
}

/// In the style of the main window's bubble, with a line between items.
private struct BackgroundBubble: View {
    let title: String
    let url: URL?   // what "Reveal in Finder" shows; nil if unknown
    let groups: [[(String, String)]]

    var body: some View {
        VStack(alignment: .leading, spacing: ITEMS_INFO_SPACING) {
            Text(title).font(.headline)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
            ForEach(Array(groups.enumerated()), id: \.offset) { index, lines in
                if index > 0 {
                    // Own line: the system's Divider is hard to see in dark mode.
                    Rectangle()
                        .fill(Color.secondary.opacity(ITEMS_INFO_SEPARATOR_OPACITY))
                        .frame(height: ITEMS_INFO_SEPARATOR_HEIGHT)
                }
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: ITEMS_INFO_SPACING) {
                        Text(line.0).foregroundColor(.secondary)
                            .frame(width: labelWidth, alignment: .trailing)
                        value(line.1)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.callout)
                }
            }
            HStack {
                Spacer()
                Button(ITEMS_BUTTON_REVEAL) {
                    if let url = url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
                .disabled(!(url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false))
            }
        }
        .padding(ITEMS_INFO_PADDING)
        .frame(width: ITEMS_INFO_WIDTH)
    }

    /// The label column is as wide as this bubble's longest label, in the font it is drawn with.
    private var labelWidth: CGFloat { infoLabelWidth(groups.joined().map(\.0), padding: ITEMS_INFO_KEY_PADDING) }

    /// Selectable (to copy a path) where macOS allows it.
    @ViewBuilder private func value(_ text: String) -> some View {
        if #available(macOS 12.0, *) { Text(text).textSelection(.enabled) } else { Text(text) }
    }
}
