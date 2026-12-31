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

// MARK: - Constants

// List
private let TEXT_POPULATING = "Populating list, please wait…"
private let TEXT_NO_ITEMS = "No items"
private let TEXT_NO_MATCHES = "No matches"

// Search field (full width, under the title bar)
private let EMPTY_SECTION_INDENT: CGFloat = 26
private let FILTER_MENU_MIN_WIDTH: CGFloat = 130   // the state filter button beside the search field
private let FILTER_MENU_SPACING: CGFloat = 8
private let HELP_FILTER = "Show everything, only Login Items\nor only jobs in a specific state"
private let HELP_REFRESH = "Refresh the contents of the list"
private let SYMBOL_REFRESH = "arrow.clockwise"
private let SEARCH_BOTTOM_PADDING: CGFloat = 4
private let SEARCH_PLACEHOLDER = "Search"
private let SEARCH_TOP_PADDING: CGFloat = 10
private let SYMBOL_FILTER = "line.horizontal.3.decrease.circle"
private let SYMBOL_FILTER_ACTIVE = "line.horizontal.3.decrease.circle.fill"

// Section header
private let HEADER_SPACING: CGFloat = 6

/// Moves the smaller path text down so it sits on the title's baseline.
private let HEADER_PATH_VERTICAL_OFFSET: CGFloat = 1.0
private let HELP_SELECT_ALL_FORMAT = "Select all in %@"
private let HELP_COLLAPSE = "Collapse section"
private let HELP_EXPAND = "Expand section"
private let SYMBOL_CHEVRON = "chevron.right"
private let CHEVRON_EXPANDED_DEGREES: Double = 90
private let CHEVRON_COLLAPSED_DEGREES: Double = 0
private let CHEVRON_FRAME_SIZE: CGFloat = 14

// "Login Applications" section (the Open at Login list of System Settings)
private let LOGIN_SECTION_TITLE = "Login Applications"
private let LOGIN_SECTION_SUBTITLE = "Open at Login"
private let TEXT_LOGIN_LOADING = "Reading the list of login applications…"

// Rows
private let ROW_SPACING: CGFloat = 8
private let ROW_VERTICAL_PADDING: CGFloat = 1
private let ROW_TRAILING_MIN_SPACER: CGFloat = 8
private let STATUS_DOT_SIZE: CGFloat = 8
private let STATUS_DOT_NOT_LOADED_OPACITY: Double = 0.4

private let SYMBOL_DISABLED = "nosign"
private let SYMBOL_HIDDEN = "eye.slash.fill"
private let SYMBOL_MISSING_BINARY = "exclamationmark.triangle.fill"
private let SYMBOL_PARSE_ERROR = "xmark.octagon.fill"
private let SYMBOL_PROTECTED = "lock.fill"
private let SYMBOL_UNLOCKED = "lock.open.fill"

// Right-click menu on a row
private let MENU_ENABLE = "Enable"
private let MENU_DISABLE = "Disable"
private let MENU_UNLOCK = "Unlock job"
private let MENU_LOCK = "Lock again"

// Shown instead of Enable / Disable (greyed, not clickable) when a job's status cannot be changed
private let MENU_CANNOT_CHANGE = "Cannot change status:"
private let MENU_REASON_NO_LABEL = "Entry has no \"Label\" key"
private let MENU_REASON_UNREADABLE = "Plist cannot be read"
private let MENU_REASON_APPLE = "Apple system job"
private let MENU_REASON_LABEL_ELSEWHERE = "Label already used by another file"
private let HELP_DISABLED = "Disabled in launchd: it will not load until enabled again (launchctl enable or System Settings → Login Items)"
private let HELP_INFO = "Show details"
private let HELP_PROTECTED = "Apple system job — protected"
private let HELP_UNLOCKED = "You unlocked it until you quit:\nit can be changed and removed."
private let HELP_HIDDEN = "This is a hidden file that is suspicious and may hide malware; further analysis is strongly recommended."
private let SYMBOL_INFO = "info.circle"
private let WARNING_TOOLTIP_SEPARATOR = "\n"  // between several problems in the row's ⚠ tooltip

// Bottom bar
private let BUTTON_REMOVE = "Remove"
private let BUTTON_CLOSE = "Close"
private let BOTTOM_BAR_PADDING: CGFloat = 12
private let SELECTED_COUNT_FORMAT = "%@ selected"
private let BOTTOM_BAR_SPACING: CGFloat = 8

// Status area ("N selected" or spinner + "Scanning…" / "Removing…") has a fixed width,
// so the legend after it never moves. Sized for the widest of those, with a 3-digit count.
private let STATUS_WIDTH_SAMPLE_COUNT = 999
private let STATUS_SPINNER_WIDTH: CGFloat = 16
private let STATUS_AREA_EXTRA_PADDING: CGFloat = 4

// Remove and Close share one width: the wider title plus this much extra label room.
private let BUTTON_EXTRA_LABEL_WIDTH: CGFloat = 16

// State legend (bottom bar, one line after the selection count)
private let LEGEND_LEADING_GAP: CGFloat = 10  // extra margin after the fixed-width status area
private let LEGEND_DOT_SYMBOL = "circle.fill"
private let LEGEND_DOT_POINT_SIZE: CGFloat = 8  // same visual size as the row dots
private let LEGEND_DOT_TEXT_GAP = " "  // between a dot and its word
private let LEGEND_ITEM_GAP = "    "  // between the three entries
private let LEGEND_TEXT_RUNNING = "Running"
private let LEGEND_TEXT_IDLE = "Idle"
private let LEGEND_TEXT_NOT_LOADED = "Not loaded"
private let LEGEND_HELP = "• Running: has a live process.\n• Idle: loaded, waiting for its trigger.\n• Not loaded: launchd has not loaded this job\n(i.e. disabled, stopped, added since login or unusable)."

// Remove confirmation (one item)
private let CONFIRM_TITLE_FORMAT = "Remove %@ item%@?"
private let CONFIRM_MESSAGE = "Each job will be unloaded and its plist moved to the Trash; items in /Library need your administrator password."
private let CONFIRM_LOGIN_MESSAGE = "Login applications are only removed from the \"Open at Login\" list but they remain installed; add them again in System Settings → General if needed."
private let CONFIRM_LOGIN_NAME_FORMAT = "%@ (login item)"
private let CONFIRM_MAX_LISTED_NAMES = 12
private let CONFIRM_MORE_FORMAT = "\n… and %@ more"
private let PLURAL_SUFFIX = "s"
private let SINGULAR_COUNT = 1
private let NAME_LIST_SEPARATOR = "\n"
private let BUTTON_CANCEL = "Cancel"

// File-name list, shown in the alert's accessory view (its own block above the buttons).
// NSAlert makes itself at least as wide as its accessory view, so the list sets the dialog's
// width: each name on one line, up to this maximum; longer names are shortened in the middle.
private let CONFIRM_LIST_MAX_WIDTH: CGFloat = 480

// Unlock confirmation and its reminder in the Remove dialog
private let BUTTON_UNLOCK = "Unlock"
private let CONFIRM_UNLOCKED_NOTE = "Includes a job named like an Apple job that you unlocked."
private let UNLOCK_CONFIRM_MESSAGE = "Its name implies Apple; inside, the used binary is signed by Apple but the binary is a script interpreter. What it really runs cannot be verified. Check with  ⓘ  first.\nIt will only stay unlocked until you quit."
private let UNLOCK_CONFIRM_TITLE = "Unlock suspicious job?"

// Remove confirmation (more than one item)
private let MULTI_CONFIRM_THRESHOLD = 1   // a warning is shown when more than this many are ticked
private let MULTI_CONFIRM_MESSAGE = "Do you confirm unloading and deleting all selected entries?"
private let MULTI_CONFIRM_LOGINS_ONLY_MESSAGE = "Do you confirm removing these login entries from the list?"
private let BUTTON_YES = "Yes"
private let BUTTON_NO = "No"

// Info popover: While the details are being gathered, a spinner takes the place of the ⓘ icon,
// but only if that takes longer; quicker loads open the bubble without any flash of a spinner.
private let INFO_SPINNER_DELAY_SECONDS: TimeInterval = 0.150
private let INFO_WIDTH: CGFloat = 460
private let INFO_PADDING: CGFloat = 14
private let INFO_SPACING: CGFloat = 8
private let INFO_KEY_PADDING: CGFloat = 20   // added to the longest label's width
private let BUTTON_REVEAL = "Reveal in Finder"

// Issues sheet
private let ISSUES_TITLE = "Some items need attention"
private let ISSUES_SUBTITLE = "The other selected items were removed normally."
private let ISSUES_PREFIX_WARNING = "Warning: "
private let ISSUES_PREFIX_FAILED = "Not removed: "
private let ISSUES_PREFIX_FAILED_CHANGE = "Not changed: "   // Enable / Disable
private let BUTTON_ACKNOWLEDGE = "Acknowledge"   // closes the issues sheet (Return)
private let ISSUES_WIDTH: CGFloat = 520
private let ISSUES_PADDING: CGFloat = 16
private let ISSUES_SPACING: CGFloat = 10
private let ISSUE_LINE_SPACING: CGFloat = 2

/// The list grows with its entries up to this height, then scrolls.
private let ISSUES_LIST_MAX_HEIGHT: CGFloat = 320

private func plural(_ n: Int) -> String { n == SINGULAR_COUNT ? "" : PLURAL_SUFFIX }

struct ContentView: View {
    @ObservedObject var store: Store

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: FILTER_MENU_SPACING) {
                FilterMenu(filter: $store.stateFilter)
                SearchField(text: $store.filter)
                Button(action: store.refresh) { Image(systemName: SYMBOL_REFRESH) }
                    .buttonStyle(BorderlessButtonStyle())
                    .disabled(store.isBusy)
                    .help(HELP_REFRESH)
                    .accessibilityLabel(Text(HELP_REFRESH))
            }
                .padding(.horizontal, BOTTOM_BAR_PADDING)
                .padding(.top, SEARCH_TOP_PADDING)
                .padding(.bottom, SEARCH_BOTTOM_PADDING)
            List {
                if !store.hasLoaded {
                    Text(TEXT_POPULATING).foregroundColor(.secondary)
                } else {
                    if store.showsLoginSection {
                        LoginSection(store: store, isCollapsed: collapsedBinding(Store.loginSectionID))
                    }
                    ForEach(store.showsJobSections ? Category.allCases : []) { category in
                        Section(header: SectionHeader(
                                    title: category.title, subtitle: category.displayPath,
                                    count: store.visibleItems(category).count, isBusy: store.isBusy,
                                    allSelected: Binding(get: { store.allSelected(category) },
                                                         set: { store.setAll(category, $0) }),
                                    isCollapsed: collapsedBinding(category.id),
                                    isTop: category == .userAgents && !store.showsLoginSection)) {
                            if !store.collapsed.contains(category.id) {
                                let rows = store.visibleItems(category)
                                if rows.isEmpty {
                                    Text(store.isFiltering ? TEXT_NO_MATCHES : TEXT_NO_ITEMS)
                                        .foregroundColor(.secondary)
                                        .padding(.leading, EMPTY_SECTION_INDENT)
                                }
                                ForEach(rows) { item in
                                    ItemRow(item: item, store: store)
                                }
                            }
                        }
                    }
                }
            }
            // Inset style: uniform rows, and section headers without the hover-only disclosure arrow
            // (we draw our own, always-visible chevron instead).
            .listStyle(InsetListStyle())
            // A new search shows a freshly built list (scrolled to the top) instead of SwiftUI
            // animating rows in and out: bringing many rows back at once (deleting letters, Escape)
            // otherwise trips NSTableView's "reentrant operation" warning.
            .id("\(store.filter)|\(store.stateFilter)|\(store.listGeneration)")

            Divider()

            HStack(spacing: BOTTOM_BAR_SPACING) {
                HStack(spacing: BOTTOM_BAR_SPACING) {
                    if store.isBusy {
                        ProgressView().controlSize(.small).frame(width: STATUS_SPINNER_WIDTH)
                    }
                    Text(store.isBusy ? store.status : String(format: SELECTED_COUNT_FORMAT, String(store.selected.count)))
                        .foregroundColor(.secondary)
                        .font(.callout)
                        .lineLimit(1)
                }
                .frame(width: Self.statusAreaWidth, alignment: .leading)
                StateLegend()
                    .padding(.leading, LEGEND_LEADING_GAP)
                    .layoutPriority(-1)   // truncates before anything else in the bar
                Spacer(minLength: 0)
                Button { confirmAndRemove() } label: {
                    Text(BUTTON_REMOVE).frame(width: Self.buttonLabelWidth)
                }
                .disabled(store.selected.isEmpty || store.isBusy)
                .fixedSize()
                // Default button (Return). Escape also quits; that is handled in DaemonSlayerApp.swift
                // because a SwiftUI button can carry only one keyboard shortcut.
                Button { NSApp.terminate(nil) } label: {
                    Text(BUTTON_CLOSE).frame(width: Self.buttonLabelWidth)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(store.isModifying)
                .fixedSize()
            }
            .padding(BOTTOM_BAR_PADDING)
        }
        // Min/max sizes are owned by the NSWindow (see DaemonSlayerApp.swift), not by SwiftUI.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $store.showIssues) {
            IssuesView(issues: store.issues,
                       subtitle: store.othersSucceeded ? ISSUES_SUBTITLE : nil,
                       failedPrefix: store.issuesFromRemoval ? ISSUES_PREFIX_FAILED : ISSUES_PREFIX_FAILED_CHANGE) {
                store.showIssues = false
            }
        }
    }

    /// Widest possible status content, measured once in the callout font:
    /// either the spinner + a busy text or "999 selected" (shown without a spinner).
    private static let statusAreaWidth: CGFloat = {
        let font = NSFont.preferredFont(forTextStyle: .callout)
        func width(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }
        let busy = (Store.busyStatusTexts.map(width).max() ?? 0) + STATUS_SPINNER_WIDTH + BOTTOM_BAR_SPACING
        let idle = width(String(format: SELECTED_COUNT_FORMAT, String(STATUS_WIDTH_SAMPLE_COUNT)))
        return ceil(max(busy, idle) + STATUS_AREA_EXTRA_PADDING)
    }()

    /// One label width for both buttons, from the wider title in the standard button font.
    private static let buttonLabelWidth: CGFloat = {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let widest = [BUTTON_REMOVE, BUTTON_CLOSE]
            .map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return ceil(widest + BUTTON_EXTRA_LABEL_WIDTH)
    }()

    /// Modal confirmation before removing. One item: names it. More than one: the stronger
    /// multi-removal warning with Yes / No. Nothing happens unless confirmed, and exactly
    /// the items listed in the dialog are the ones removed (captured before it opens).
    private func confirmAndRemove() {
        let targets = store.selectedItems
        let logins = store.selectedLoginItems
        let names = targets.map(\.fileName)
            + logins.map { String(format: CONFIRM_LOGIN_NAME_FORMAT, $0.fileName) }
        guard !names.isEmpty else { return }
        var list = names.prefix(CONFIRM_MAX_LISTED_NAMES).joined(separator: NAME_LIST_SEPARATOR)
        if names.count > CONFIRM_MAX_LISTED_NAMES {
            list += String(format: CONFIRM_MORE_FORMAT, String(names.count - CONFIRM_MAX_LISTED_NAMES))
        }

        let alert = NSAlert()
        alert.alertStyle = .warning
        if names.count > MULTI_CONFIRM_THRESHOLD {
            alert.messageText = targets.isEmpty ? MULTI_CONFIRM_LOGINS_ONLY_MESSAGE : MULTI_CONFIRM_MESSAGE
            alert.addButton(withTitle: BUTTON_YES)   // first button = default (Return)
            alert.addButton(withTitle: BUTTON_NO)    // second button = Escape
        } else {
            alert.messageText = String(format: CONFIRM_TITLE_FORMAT, String(names.count), plural(names.count))
            alert.informativeText = targets.isEmpty ? "" : CONFIRM_MESSAGE
            alert.addButton(withTitle: BUTTON_REMOVE)
            alert.addButton(withTitle: BUTTON_CANCEL)
        }
        if !logins.isEmpty {
            alert.informativeText += (alert.informativeText.isEmpty ? "" : "\n\n") + CONFIRM_LOGIN_MESSAGE
        }
        if targets.contains(where: \.isUnlocked) {
            alert.informativeText += (alert.informativeText.isEmpty ? "" : "\n\n") + CONFIRM_UNLOCKED_NOTE
        }
        alert.accessoryView = Self.nameList(list)
        if alert.runModal() == .alertFirstButtonReturn {
            store.remove(targets, loginItems: logins)
        }
    }

    /// The file names as a selectable label, one per line, in a small monospaced font.
    /// Sized by AppKit to its text; capped at CONFIRM_LIST_MAX_WIDTH, beyond which each line
    /// is shortened in the middle instead of wrapping.
    fileprivate static func nameList(_ text: String) -> NSTextField {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        let label = NSTextField(labelWithAttributedString: NSAttributedString(
            string: text, attributes: [.font: font, .paragraphStyle: style, .foregroundColor: NSColor.labelColor]))
        label.isSelectable = true
        label.sizeToFit()
        if label.frame.width > CONFIRM_LIST_MAX_WIDTH { label.setFrameSize(NSSize(width: CONFIRM_LIST_MAX_WIDTH, height: label.frame.height)) }
        return label
    }

    private func collapsedBinding(_ sectionID: Int) -> Binding<Bool> {
        Binding(get: { store.collapsed.contains(sectionID) },
                set: { if $0 { store.collapsed.insert(sectionID) } else { store.collapsed.remove(sectionID) } })
    }
}

struct SectionHeader: View {
    let title: String
    let subtitle: String
    let count: Int
    let isBusy: Bool
    @Binding var allSelected: Bool
    @Binding var isCollapsed: Bool

    var isTop = false   // macOS draws its own line under the top header

    /// macOS 11 & 12 only: their lists draw no line under the other headers.
    private var needsDivider: Bool { if #available(macOS 13.0, *) { return false } else { return !isTop } }

    var body: some View {
        HStack(spacing: HEADER_SPACING) {
            Toggle("", isOn: $allSelected)
                .toggleStyle(CheckboxToggleStyle())
                .labelsHidden()
                .disabled(count == 0 || isBusy)
                .help(String(format: HELP_SELECT_ALL_FORMAT, subtitle))
                .accessibilityLabel(Text(String(format: HELP_SELECT_ALL_FORMAT, subtitle)))
            Text(title).font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundColor(.secondary)
                .offset(y: HEADER_PATH_VERTICAL_OFFSET)
            Spacer()
            Text(String(count)).font(.caption).foregroundColor(.secondary)
            Button { isCollapsed.toggle() } label: {
                Image(systemName: SYMBOL_CHEVRON)
                    .rotationEffect(.degrees(isCollapsed ? CHEVRON_COLLAPSED_DEGREES : CHEVRON_EXPANDED_DEGREES))
                    .frame(width: CHEVRON_FRAME_SIZE, height: CHEVRON_FRAME_SIZE)
            }
            .buttonStyle(BorderlessButtonStyle())
            .help(isCollapsed ? HELP_EXPAND : HELP_COLLAPSE)
            .accessibilityLabel(Text(isCollapsed ? HELP_EXPAND : HELP_COLLAPSE))
        }
        .overlay(Group { if needsDivider { Divider().offset(y: HEADER_SPACING) } }, alignment: .bottom)
    }
}

/// The first section: the apps that open at login. They can only be ticked and removed.
struct LoginSection: View {
    @ObservedObject var store: Store
    @Binding var isCollapsed: Bool

    var body: some View {
        let rows = store.visibleLoginItems
        Section(header: SectionHeader(
                    title: LOGIN_SECTION_TITLE, subtitle: LOGIN_SECTION_SUBTITLE,
                    count: rows.count, isBusy: store.isBusy,
                    allSelected: Binding(get: { store.allLoginItemsSelected },
                                         set: { store.setAllLoginItems($0) }),
                    isCollapsed: $isCollapsed, isTop: true)) {
            if !isCollapsed {
                if !store.loginLoaded {
                    note(TEXT_LOGIN_LOADING)
                } else if let error = store.loginError {
                    note(error)
                } else if rows.isEmpty {
                    // The "Login items" filter alone hides nothing here: only search text can.
                    note(store.filter.trimmingCharacters(in: .whitespaces).isEmpty ? TEXT_NO_ITEMS : TEXT_NO_MATCHES)
                }
                ForEach(rows) { item in
                    LoginRow(item: item, store: store)
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, EMPTY_SECTION_INDENT)
    }
}

struct LoginRow: View {
    let item: LoginItem
    @ObservedObject var store: Store

    var body: some View {
        HStack(spacing: ROW_SPACING) {
            Toggle("", isOn: Binding(get: { store.selected.contains(item.id) },
                                     set: { _ in store.toggle(item) }))
                .toggleStyle(CheckboxToggleStyle())
                .labelsHidden()
                .disabled(store.isBusy)
                .accessibilityLabel(Text(item.fileName))

            // No launchd state: an empty space keeps the names aligned with the job rows.
            Color.clear.frame(width: STATUS_DOT_SIZE, height: STATUS_DOT_SIZE)

            Text(item.fileName)
                .lineLimit(1)
                .truncationMode(.middle)

            let warnings = item.warnings
            if !warnings.isEmpty {
                Image(systemName: SYMBOL_MISSING_BINARY).foregroundColor(.orange).help(warnings.joined(separator: WARNING_TOOLTIP_SEPARATOR))
            }

            Spacer(minLength: ROW_TRAILING_MIN_SPACER)

            InfoButton(store: store, title: item.fileName,
                         url: item.path.isEmpty ? nil : URL(fileURLWithPath: item.path),
                     inspect: { Inspector.details(for: item) })
        }
        .padding(.vertical, ROW_VERTICAL_PADDING)
    }
}

/// The ⓘ button at the end of a row, with its popover. Shared by job rows and login rows.
struct InfoButton: View {
    let store: Store
    let title: String
    let url: URL?
    let inspect: () -> ItemDetails
    @StateObject private var info = InfoModel()

    var body: some View {
        // Details are gathered first and the popover opens once they are ready,
        // so it never resizes while it is on screen.
        Button { info.load(inspect) { store.openInfo = info; info.isShown = true } } label: {
            Image(systemName: SYMBOL_INFO)
        }
        .buttonStyle(BorderlessButtonStyle())
        .disabled(info.isLoading)
        // The icon stays in place (so the row never shifts) but is hidden behind the spinner.
        .opacity(info.showsSpinner ? 0 : 1)
        .overlay(Group { if info.showsSpinner { ProgressView().controlSize(.small) } })
        .help(HELP_INFO)
        .accessibilityLabel(Text(HELP_INFO))
        .popover(isPresented: isShown, arrowEdge: .trailing) {
            InfoView(title: title, url: url, details: info.details)
        }
    }

    /// After the app closes the bubble itself (with Escape) SwiftUI writes "closed" back while
    /// it is redrawing. Publishing then is not allowed, so a write that changes nothing is dropped.
    private var isShown: Binding<Bool> {
        Binding(get: { info.isShown },
                set: { if info.isShown != $0 { info.isShown = $0 } })
    }
}

struct ItemRow: View {
    let item: LaunchItem
    @ObservedObject var store: Store

    var body: some View {
        HStack(spacing: ROW_SPACING) {
            Toggle("", isOn: Binding(get: { store.selected.contains(item.id) },
                                     set: { _ in store.toggle(item) }))
                .toggleStyle(CheckboxToggleStyle())
                .labelsHidden()
                .disabled(item.isProtected || store.isBusy)
                .accessibilityLabel(Text(item.fileName))   // VoiceOver: "<file name>, checkbox"

            Circle()
                .fill(stateColor(item.state))
                .frame(width: STATUS_DOT_SIZE, height: STATUS_DOT_SIZE)
                .help(item.state.description)

            Text(item.fileName)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundColor(item.isHidden ? .red : (item.isProtected ? .secondary : .primary))

            if item.isDisabled {
                Image(systemName: SYMBOL_DISABLED).foregroundColor(.red).help(HELP_DISABLED)
            }
            if item.isProtected {
                Image(systemName: SYMBOL_PROTECTED).foregroundColor(.secondary).help(HELP_PROTECTED)
            } else if item.isUnlocked {
                Image(systemName: SYMBOL_UNLOCKED).foregroundColor(.secondary).help(HELP_UNLOCKED)
            }
            // Same problems the ⓘ popover lists; hover shows them. A broken plist gets the red icon instead.
            let warnings = item.warnings
            if item.parseError != nil {
                Image(systemName: SYMBOL_PARSE_ERROR).foregroundColor(.red).help(warnings.joined(separator: WARNING_TOOLTIP_SEPARATOR))
            } else if !warnings.isEmpty {
                Image(systemName: SYMBOL_MISSING_BINARY).foregroundColor(.orange).help(warnings.joined(separator: WARNING_TOOLTIP_SEPARATOR))
            }
            if item.isHidden {
                Image(systemName: SYMBOL_HIDDEN).foregroundColor(.red).help(HELP_HIDDEN)
            }

            Spacer(minLength: ROW_TRAILING_MIN_SPACER)

            InfoButton(store: store, title: item.fileName, url: item.url,
                     inspect: { Inspector.details(for: item) })
        }
        .padding(.vertical, ROW_VERTICAL_PADDING)
        .contextMenu { jobMenu }
    }

    /// Right-click menu: Enable / Disable this one job, plain text items (no icons, same on every
    /// macOS version). Only the one that makes sense is active. A job whose status can never be
    /// changed gets two greyed lines saying why, instead.
    @ViewBuilder private var jobMenu: some View {
        if let reason = cannotChangeReason {
            Text(MENU_CANNOT_CHANGE)
            Text(reason)
        } else {
            let idle = !store.isBusy   // nothing while other work runs
            Button(MENU_ENABLE) { store.setEnabled(item, true) }
                // Disabled or simply not loaded right now: enabling loads it.
                .disabled(!idle || !(item.isDisabled || item.state == .notLoaded))
            Divider()
            Button(MENU_DISABLE) { store.setEnabled(item, false) }
                .disabled(!idle || item.isDisabled)
        }
        // Only for a protected job that runs an interpreter: unlock it (this session), or lock it again.
        if item.canBeUnlocked {
            Divider()
            if item.isUnlocked {
                Button(MENU_LOCK) { store.lock(item) }.disabled(store.isBusy)
            } else {
                Button(MENU_UNLOCK) { confirmAndUnlock() }.disabled(store.isBusy)
            }
        }
    }

    /// Asks before unlocking: this is the one way to make a protected job removable.
    private func confirmAndUnlock() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = UNLOCK_CONFIRM_TITLE
        alert.informativeText = UNLOCK_CONFIRM_MESSAGE
        alert.addButton(withTitle: BUTTON_UNLOCK)
        alert.addButton(withTitle: BUTTON_CANCEL)
        alert.accessoryView = ContentView.nameList(item.fileName)   // the file name at the bottom, as in the Remove dialog
        if alert.runModal() == .alertFirstButtonReturn { store.unlock(item) }
    }

    /// Why launchctl can never enable/disable this job (it needs a readable plist with a Label;
    /// Apple jobs are never changed) or nil if it can.
    private var cannotChangeReason: String? {
        if item.parseError != nil { return MENU_REASON_UNREADABLE }
        if item.label == nil { return MENU_REASON_NO_LABEL }
        if item.isProtected { return MENU_REASON_APPLE }
        if item.labelOwner != nil { return MENU_REASON_LABEL_ELSEWHERE }
        return nil
    }
}

/// The one place state colours are defined; rows and the legend both use it, so they always match.
func stateColor(_ state: RuntimeState) -> Color {
    switch state {
    case .running:   return .green
    case .loaded:    return .yellow
    case .notLoaded: return Color.secondary.opacity(STATUS_DOT_NOT_LOADED_OPACITY)
    case .unknown:   return .clear
    }
}

/// "● Running    ● Idle    ● Not loaded" as a single Text (one string, one line),
/// with each dot drawn in exactly the row colour for that state.
struct StateLegend: View {
    var body: some View {
        (entry(.running(pid: 0), LEGEND_TEXT_RUNNING) + Text(LEGEND_ITEM_GAP)
         + entry(.loaded, LEGEND_TEXT_IDLE) + Text(LEGEND_ITEM_GAP)
         + entry(.notLoaded, LEGEND_TEXT_NOT_LOADED))
            .font(.caption)
            .foregroundColor(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .help(LEGEND_HELP)
    }

    private func entry(_ state: RuntimeState, _ word: String) -> Text {
        Text(Image(systemName: LEGEND_DOT_SYMBOL))
            .font(.system(size: LEGEND_DOT_POINT_SIZE))
            .foregroundColor(stateColor(state))
        + Text(LEGEND_DOT_TEXT_GAP + word)
    }
}

final class InfoModel: ObservableObject {
    @Published private(set) var details = ItemDetails()
    @Published private(set) var isLoading = false

    /// This row's details bubble is open (the popover is bound to it).
    @Published var isShown = false

    /// The details are taking longer than INFO_SPINNER_DELAY_SECONDS: show the spinner.
    @Published private(set) var showsSpinner = false

    /// Tells loads apart, so a delayed spinner of an earlier load can never show up in a later one.
    private var loadNumber = 0

    /// Always re-inspects (PID and state change), then calls `done` on the main thread.
    func load(_ inspect: @escaping () -> ItemDetails, done: @escaping () -> Void) {
        guard !isLoading else { return }
        isLoading = true
        loadNumber += 1
        let thisLoad = loadNumber
        DispatchQueue.main.asyncAfter(deadline: .now() + INFO_SPINNER_DELAY_SECONDS) { [weak self] in
            if let self = self, self.isLoading, self.loadNumber == thisLoad { self.showsSpinner = true }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let d = inspect()
            DispatchQueue.main.async {
                self.details = d
                self.isLoading = false
                self.showsSpinner = false   // the ⓘ is back as the bubble opens
                done()
            }
        }
    }
}

/// Width of the label column of a ⓘ bubble: its longest label, in the callout font the labels
/// are drawn with, plus `padding`. Shared with the background items bubble (BackgroundItems.swift).
func infoLabelWidth(_ labels: [String], padding: CGFloat) -> CGFloat {
    let font = NSFont.preferredFont(forTextStyle: .callout)
    let widest = labels.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
    return widest.rounded(.up) + padding
}

struct InfoView: View {
    let title: String
    let url: URL?   // what "Reveal in Finder" shows; nil if unknown
    let details: ItemDetails

    private var labelWidth: CGFloat { infoLabelWidth(details.rows.map(\.0), padding: INFO_KEY_PADDING) }

    var body: some View {
        VStack(alignment: .leading, spacing: INFO_SPACING) {
            // Title centred across the popover (long names wrap, each line centred).
            Text(title).font(.headline)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
            ForEach(details.warnings, id: \.self) { w in
                Label(w, systemImage: SYMBOL_MISSING_BINARY)
                    .foregroundColor(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(details.rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .firstTextBaseline, spacing: INFO_SPACING) {
                    Text(row.0).foregroundColor(.secondary)
                        .frame(width: labelWidth, alignment: .trailing)
                    Text(row.1)
                        .textSelectionIfAvailable()
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout)
            }
            HStack {
                Spacer()
                Button(BUTTON_REVEAL) {
                    if let url = url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
                .disabled(!(url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false))
            }
        }
        .padding(INFO_PADDING)
        .frame(width: INFO_WIDTH)
    }
}

struct IssuesView: View {
    let issues: [RemovalIssue]
    let subtitle: String?
    let failedPrefix: String
    let dismiss: () -> Void
    /// Height of all entries, measured; the scroll area takes exactly this (up to the maximum).
    @State private var listHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: ISSUES_SPACING) {
            Label(ISSUES_TITLE, systemImage: SYMBOL_MISSING_BINARY)
                .font(.headline)
                .foregroundColor(.orange)
            if let subtitle = subtitle {
                Text(subtitle).font(.callout).foregroundColor(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: ISSUES_SPACING) {
                    ForEach(Array(issues.enumerated()), id: \.element.id) { index, issue in
                        if index > 0 { Divider() }   // between entries only
                        VStack(alignment: .leading, spacing: ISSUE_LINE_SPACING) {
                            Text(issue.path).font(Font.callout.weight(.medium))
                                .textSelectionIfAvailable()
                            Text((issue.partial ? ISSUES_PREFIX_WARNING : failedPrefix) + issue.reason)
                                .font(.callout)
                                .foregroundColor(issue.partial ? .secondary : .red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GeometryReader { g in
                    Color.clear.preference(key: IssuesListHeightKey.self, value: g.size.height)
                })
            }
            .frame(height: min(listHeight, ISSUES_LIST_MAX_HEIGHT))
            .onPreferenceChange(IssuesListHeightKey.self) { listHeight = $0 }
            HStack {
                Spacer()
                Button(BUTTON_ACKNOWLEDGE, action: dismiss).keyboardShortcut(.defaultAction)
            }
        }
        .padding(ISSUES_PADDING)
        .frame(width: ISSUES_WIDTH)
    }
}

/// The state filter: a visible button (icon + current choice) in front of the search field.
/// Its menu lists the StateFilter choices with a checkmark on the active one.
struct FilterMenu: View {
    @Binding var filter: StateFilter

    var body: some View {
        Menu {
            Picker("", selection: $filter) {
                ForEach(StateFilter.allCases, id: \.self) { option in
                    Text(option.title).tag(option)
                    if option.endsMenuGroup { Divider() }
                }
            }
            .pickerStyle(InlinePickerStyle())
            .labelsHidden()
        } label: {
            Label(filter.title, systemImage: filter == .all ? SYMBOL_FILTER : SYMBOL_FILTER_ACTIVE)
        }
        .menuStyle(BorderlessButtonMenuStyle())
        .frame(minWidth: FILTER_MENU_MIN_WIDTH)
        .fixedSize()
        .help(HELP_FILTER)
    }
}

/// AppKit's search field: rounded, grey magnifying glass, "Search" placeholder and a clear (×) button,
/// on every macOS version (SwiftUI's `.searchable` needs macOS 12 and a toolbar).
struct SearchField: NSViewRepresentable {
    @Binding var text: String

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = SEARCH_PLACEHOLDER
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.changed(_:))   // the × button
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.text = $text
        if field.stringValue != text { field.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSSearchField { publish(field.stringValue) }
        }
        @objc func changed(_ field: NSSearchField) { publish(field.stringValue) }

        /// Hands the text to SwiftUI on the next run-loop turn, outside AppKit's text handling,
        /// so the list never updates inside another update (NSTableView reentrancy warning).
        private func publish(_ value: String) {
            DispatchQueue.main.async {
                if self.text.wrappedValue != value { self.text.wrappedValue = value }
            }
        }
    }
}

/// Carries the measured height of the issues list up to IssuesView.
private struct IssuesListHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

extension View {
    /// `.textSelection` exists only on macOS 12+.
    @ViewBuilder func textSelectionIfAvailable() -> some View {
        if #available(macOS 12.0, *) { self.textSelection(.enabled) } else { self }
    }
}
