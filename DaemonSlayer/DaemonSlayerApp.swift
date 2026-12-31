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
import ServiceManagement
import SwiftUI

// MARK: - Constants

/// The app's name, as the user sees it: read from the app bundle (Xcode fills CFBundleName
/// from the PRODUCT_NAME build setting), so a renamed product renames every title, prompt
/// and menu text. Shared by all files.
let APP_NAME = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? ProcessInfo.processInfo.processName

private let WINDOW_TITLE = APP_NAME
private let WINDOW_AUTOSAVE_NAME = "MainWindow"
private let WINDOW_DEFAULT_WIDTH: CGFloat = 560
private let WINDOW_DEFAULT_HEIGHT: CGFloat = 610
private let WINDOW_MIN_WIDTH: CGFloat = 500
private let WINDOW_MIN_HEIGHT: CGFloat = 456
private let WINDOW_MAX_WIDTH: CGFloat = 820
private let WINDOW_MAX_HEIGHT: CGFloat = 760

private let CONTENT_MIN_SIZE = NSSize(width: WINDOW_MIN_WIDTH, height: WINDOW_MIN_HEIGHT)
private let CONTENT_MAX_SIZE = NSSize(width: WINDOW_MAX_WIDTH, height: WINDOW_MAX_HEIGHT)
private let CENTER_DIVISOR: CGFloat = 2
private let KEY_CODE_ESCAPE: UInt16 = 53
private let KEY_CODE_PAGE_UP: UInt16 = 116
private let KEY_CODE_PAGE_DOWN: UInt16 = 121
private let KEY_CODE_HOME: UInt16 = 115
private let KEY_CODE_END: UInt16 = 119
private let KEY_CODE_RETURN: UInt16 = 36
private let KEY_CODE_KEYPAD_ENTER: UInt16 = 76

/// Page Up/Down keep this much of the previous page visible, for orientation.
private let PAGE_SCROLL_OVERLAP: CGFloat = 24

private let KEY_BACKGROUND_ITEMS = "b"   // ⌘B
private let KEY_HIDE = "h"
private let KEY_LOGIN_ITEMS = "l"   // with Shift: ⇧⌘L
private let KEY_NONE = ""
private let KEY_QUIT = "q"
private let KEY_REFRESH = "r"   // ⌘R
private let MENU_ABOUT_FORMAT = "About %@"
private let MENU_ALTERNATIVE_ITEMS = "Use AppleScript for Login Items"
private let MENU_ANALYZE_BACKGROUND = "Analyze Background Items"
private let MENU_HELP = "Help"
private let MENU_HELP_ITEM_FORMAT = "%@ Help"
private let MENU_HIDE_FORMAT = "Hide %@"
private let MENU_HIDE_OTHERS = "Hide Others"
private let MENU_QUIT_FORMAT = "Quit %@"
private let MENU_REFRESH = "Refresh List Contents"
private let MENU_SERVICES = "Services"
private let MENU_SHOW_ALL = "Show All"

private let MENU_SHOW_LOGIN_ITEMS = "Show System Login Items"   // macOS 14 and earlier
private let MENU_SHOW_LOGIN_ITEMS_15 = "Show Login Items & Extensions"   // macOS 15 and later

/// macOS 11 & 12 only: System Preferences → Users & Groups. AppleScript selects its Login Items tab;
/// if that fails (e.g. permission refused) opening the pane's file shows Users & Groups.
private let USERS_GROUPS_PANE_PATH = "/System/Library/PreferencePanes/Accounts.prefPane"
private let LOGIN_ITEMS_TAB_SCRIPT = """
tell application "System Preferences"
    activate
    reveal anchor "startupItemsPref" of pane id "com.apple.preferences.users"
end tell
"""

private let LOGIN_ITEMS_SCRIPT_FLAG = "-e"
/// Long, because the first call waits for the user to answer the macOS permission question.
private let LOGIN_ITEMS_TIMEOUT_SECONDS: TimeInterval = 120

/// AppKit lifecycle (rather than SwiftUI `App`) so the menu bar and window behaviour
/// can be controlled exactly on every macOS version from 11 onwards.
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var window: NSWindow!
    private let store = Store()
    /// Token of the key monitor; kept so the monitor is owned for the app's lifetime.
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = buildMenu()

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: WINDOW_DEFAULT_WIDTH, height: WINDOW_DEFAULT_HEIGHT),
                            styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = WINDOW_TITLE
        window.delegate = self

        // No maximise / zoom and no full screen: the green button is disabled and hidden,
        // and the window can still be resized by dragging its edges.
        window.collectionBehavior = [.fullScreenNone]
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        window.standardWindowButton(.zoomButton)?.isHidden = true

        let hosting = NSHostingView(rootView: ContentView(store: store))
        if #available(macOS 13.0, *) {
            // Stop SwiftUI from pushing its own size constraints onto the window during layout
            // (source of the "-layoutSubtreeIfNeeded ... already being laid out" warning).
            hosting.sizingOptions = []
        }
        window.contentView = hosting

        // Limits are applied after the content view is installed, and are also enforced in
        // windowWillResize(_:to:) because AppKit does not reliably honour them on its own
        // once an Auto Layout content view (NSHostingView) is in charge.
        window.contentMinSize = CONTENT_MIN_SIZE
        window.contentMaxSize = CONTENT_MAX_SIZE

        // First launch: centre of the active screen. Later launches: the position and size saved
        // automatically on every move/resize (stored in the app's preferences under
        // "NSWindow Frame MainWindow"). State restoration is off so only this mechanism applies.
        window.isRestorable = false
        if window.setFrameUsingName(WINDOW_AUTOSAVE_NAME) {
            // A frame saved by an earlier version may lie outside today's limits.
            var frame = window.frame
            frame.size = windowWillResize(window, to: frame.size)
            window.setFrame(frame, display: false)
        } else {
            centerOnActiveScreen(window)
        }
        window.setFrameAutosaveName(WINDOW_AUTOSAVE_NAME)   // from now on, saved on every move/resize
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // Typing starts in the search box. Deferred: SwiftUI has not built the field yet at this point.
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let field = Self.firstSearchField(in: self.window.contentView) else { return }
            self.window.makeFirstResponder(field)
        }

        installKeyHandler()
        store.refresh()
        // Re-scan when the user comes back to the app, if the list is older than the
        // threshold in Store.swift. Deferred to the next run-loop turn so it never lands
        // inside a table-view update.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async { self?.store.refreshIfStale() }
        }
    }

    /// The search field inside the hosted SwiftUI view (found by walking the view tree).
    private static func firstSearchField(in view: NSView?) -> NSSearchField? {
        guard let view = view else { return nil }
        if let field = view as? NSSearchField { return field }
        for sub in view.subviews { if let found = firstSearchField(in: sub) { return found } }
        return nil
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// The main window is the app: closing it quits, even while the Help window is still open.
    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === window { NSApp.terminate(nil) }
    }

    /// Every way of quitting (Close, Escape, Return, ⌘Q, the menu) ends up here: refused
    /// while a removal runs, so it can never be cut off halfway.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !mustNotQuit else { NSSound.beep(); return .terminateCancel }
        return .terminateNow
    }

    /// The red close button is blocked the same way.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !mustNotQuit else { NSSound.beep(); return false }
        return true
    }

    /// Keys handled for the main window, whatever control has keyboard focus:
    ///  • Escape closes the Help window when that has the keyboard;
    ///  • Escape closes the ⓘ bubble if one is open; else it clears the search if it has text;
    ///    else it resets the state filter; else it quits (refused during a removal);
    ///  • Return while typing a search is swallowed, so it never hits the default Close button;
    ///  • Page Up / Page Down scroll the file list, no click into it needed; Home / End too,
    ///    except while the search field has text, where they move the text cursor (the search
    ///    field has the keyboard focus from the start, so an empty one must not take these keys).
    /// Left alone while a sheet is open on the window and in other windows (popovers, alerts),
    /// so those keep their normal behaviour, e.g. Escape closes them first.
    private func installKeyHandler() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // An open ⓘ bubble takes the first Escape (whichever window has the keyboard);
            // the next Escape reaches the rules below.
            if let self = self, event.keyCode == KEY_CODE_ESCAPE, let info = self.store.openInfo, info.isShown {
                info.isShown = false
                return nil
            }
            // Escape closes the Help window.
            if event.keyCode == KEY_CODE_ESCAPE, HelpWindow.shared.owns(event.window) {
                HelpWindow.shared.close()
                return nil
            }
            guard let self = self,
                  event.window === self.window,
                  self.window.attachedSheet == nil else { return event }
            // Page keys arrive with the Function flag set; ignore it but refuse real modifiers.
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard mods.isEmpty else { return event }
            // The search field's text editor has focus.
            let typing = self.window.firstResponder is NSText
            switch event.keyCode {
            case KEY_CODE_ESCAPE:
                // Escape clears the search text first, then the state filter, then quits.
                if !self.store.filter.isEmpty { self.store.filter = "" }
                else if self.store.stateFilter != .all { self.store.stateFilter = .all }
                else { NSApp.terminate(nil) }
                return nil
            case KEY_CODE_RETURN, KEY_CODE_KEYPAD_ENTER:
                return typing && !self.store.filter.isEmpty ? nil : event
            case KEY_CODE_HOME where typing && !self.store.filter.isEmpty,
                 KEY_CODE_END where typing && !self.store.filter.isEmpty:   // "where" binds per pattern
                return event
            case KEY_CODE_PAGE_UP, KEY_CODE_PAGE_DOWN, KEY_CODE_HOME, KEY_CODE_END:
                return self.scrollList(for: event.keyCode) ? nil : event
            default:
                return event
            }
        }
    }

    /// Scrolls the file list's scroll view. Returns false if there is no list to scroll.
    private func scrollList(for keyCode: UInt16) -> Bool {
        guard let content = window.contentView, let scrollView = listScrollView(in: content),
              let document = scrollView.documentView else { return false }
        let clip = scrollView.contentView
        let top = -scrollView.contentInsets.top
        let bottom = max(top, document.frame.height - clip.bounds.height + scrollView.contentInsets.bottom)
        let page = max(clip.bounds.height - PAGE_SCROLL_OVERLAP, 0)
        var y = clip.bounds.origin.y
        switch keyCode {
        case KEY_CODE_PAGE_UP:   y -= page
        case KEY_CODE_PAGE_DOWN: y += page
        case KEY_CODE_HOME:      y = top
        case KEY_CODE_END:       y = bottom
        default:                 return false
        }
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: min(max(y, top), bottom)))
        scrollView.reflectScrolledClipView(clip)
        return true
    }

    /// The scroll view that hosts the SwiftUI List (the one whose document is a table view).
    private func listScrollView(in view: NSView) -> NSScrollView? {
        if let sv = view as? NSScrollView, sv.documentView is NSTableView { return sv }
        for sub in view.subviews { if let found = listScrollView(in: sub) { return found } }
        return nil
    }

    /// Opt in to secure coding for restorable state on all supported macOS versions.
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    /// Clamps every live resize to the min/max content size constants.
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        let minFrame = sender.frameRect(forContentRect: NSRect(origin: .zero, size: CONTENT_MIN_SIZE)).size
        let maxFrame = sender.frameRect(forContentRect: NSRect(origin: .zero, size: CONTENT_MAX_SIZE)).size
        return NSSize(width: min(max(frameSize.width, minFrame.width), maxFrame.width),
                      height: min(max(frameSize.height, minFrame.height), maxFrame.height))
    }

    /// Exact centre (both axes) of the visible area of the screen under the mouse pointer,
    /// falling back to the main screen. The size is clamped to the min/max limits first.
    private func centerOnActiveScreen(_ window: NSWindow) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
                ?? NSScreen.main ?? window.screen else { return }
        let visible = screen.visibleFrame
        var frame = window.frame
        frame.size = windowWillResize(window, to: frame.size)
        frame.size.width = min(frame.size.width, visible.width)
        frame.size.height = min(frame.size.height, visible.height)
        frame.origin.x = visible.minX + (visible.width - frame.width) / CENTER_DIVISOR
        frame.origin.y = visible.minY + (visible.height - frame.height) / CENTER_DIVISOR
        window.setFrame(frame.integral, display: false)
    }

    /// Blocks zoom from the title-bar double-click and the Window menu as well.
    func windowShouldZoom(_ window: NSWindow, toFrame newFrame: NSRect) -> Bool { false }

    /// System Settings → General → Login Items (macOS 13+ through Apple's own call, which
    /// follows any renaming); on macOS 11–12 the Login Items tab of the Users & Groups pane.
    @objc private func openLoginItems(_ sender: Any?) {
        if #available(macOS 13.0, *) {
            SMAppService.openSystemSettingsLoginItems()
        } else {
            DispatchQueue.global(qos: .userInitiated).async {   // never wait for osascript on the main thread
                let result = Shell.run(TOOL_OSASCRIPT, [LOGIN_ITEMS_SCRIPT_FLAG, LOGIN_ITEMS_TAB_SCRIPT],
                                timeout: LOGIN_ITEMS_TIMEOUT_SECONDS)
                if result.status != 0 { NSWorkspace.shared.open(URL(fileURLWithPath: USERS_GROUPS_PANE_PATH)) }
            }
        }
    }

    @objc private func showHelp(_ sender: Any?) { HelpWindow.shared.show() }

    @objc private func refreshList(_ sender: Any?) { store.refresh() }

    /// Switches the login list between the native API (unticked) and AppleScript (ticked).
    @objc private func toggleLoginSource(_ sender: Any?) { store.useScriptLoginItems.toggle() }

    @objc private func analyzeBackgroundItems(_ sender: Any?) {
        BackgroundItemsSheet.show(over: window, store: store)
    }

    @objc private func quit(_ sender: Any?) { NSApp.terminate(sender) }

    /// While jobs are being changed or the background items password dialog waits for an answer.
    private var mustNotQuit: Bool { store.isModifying || BackgroundItemsSheet.isReading }

    /// Ticks the login-list choice and greys it and "Refresh List Contents" while
    /// the app is busy or a dialog or sheet is open.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(toggleLoginSource(_:)): menuItem.state = store.useScriptLoginItems ? .on : .off
        case #selector(analyzeBackgroundItems(_:)):   // the dump exists from macOS 13 onwards
            guard #available(macOS 13.0, *) else { return false }
            // Not while a removal may be asking for the password, nor while this list still is.
            return !store.isModifying && !BackgroundItemsSheet.isReading && window.attachedSheet == nil && NSApp.modalWindow == nil
        case #selector(quit(_:)):              return !mustNotQuit
        case #selector(refreshList(_:)):       break
        default:                               return true
        }
        return !store.isBusy && window.attachedSheet == nil && NSApp.modalWindow == nil
    }

    private func buildMenu() -> NSMenu {
        let main = NSMenu()
        let name = APP_NAME

        // The application menu (shown under the app's name), in Apple's standard order:
        // About · app command · Services · Hide/Hide Others/Show All · Quit.
        // The only other menu is Help (no File, Edit or Window menus).
        let appItem = NSMenuItem()
        let appMenu = NSMenu()

        appMenu.addItem(withTitle: String(format: MENU_ABOUT_FORMAT, name),
                           action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: KEY_NONE)
        appMenu.addItem(.separator())

        let loginTitle: String
        if #available(macOS 15.0, *) { loginTitle = MENU_SHOW_LOGIN_ITEMS_15 } else { loginTitle = MENU_SHOW_LOGIN_ITEMS }
        let loginItems = appMenu.addItem(withTitle: loginTitle,
                                            action: #selector(openLoginItems(_:)), keyEquivalent: KEY_LOGIN_ITEMS)
        loginItems.keyEquivalentModifierMask = [.command, .shift]
        loginItems.target = self
        appMenu.addItem(.separator())

        let refresh = appMenu.addItem(withTitle: MENU_REFRESH,
                                         action: #selector(refreshList(_:)), keyEquivalent: KEY_REFRESH)
        refresh.target = self
        let loginSource = appMenu.addItem(withTitle: MENU_ALTERNATIVE_ITEMS,
                                          action: #selector(toggleLoginSource(_:)), keyEquivalent: KEY_NONE)
        loginSource.target = self
        appMenu.addItem(.separator())
        let background = appMenu.addItem(withTitle: MENU_ANALYZE_BACKGROUND,
                                            action: #selector(analyzeBackgroundItems(_:)),
                                     keyEquivalent: KEY_BACKGROUND_ITEMS)
        background.target = self
        appMenu.addItem(.separator())

        let servicesItem = appMenu.addItem(withTitle: MENU_SERVICES, action: nil, keyEquivalent: KEY_NONE)
        let servicesMenu = NSMenu(title: MENU_SERVICES)
        servicesItem.submenu = servicesMenu
        NSApp.servicesMenu = servicesMenu   // macOS fills it in
        appMenu.addItem(.separator())

        appMenu.addItem(withTitle: String(format: MENU_HIDE_FORMAT, name),
                        action: #selector(NSApplication.hide(_:)), keyEquivalent: KEY_HIDE)
        let others = appMenu.addItem(withTitle: MENU_HIDE_OTHERS,
                                        action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: KEY_HIDE)
        others.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: MENU_SHOW_ALL,
                           action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: KEY_NONE)
        appMenu.addItem(.separator())

        let quitItem = appMenu.addItem(withTitle: String(format: MENU_QUIT_FORMAT, name),
                                          action: #selector(quit(_:)), keyEquivalent: KEY_QUIT)
        quitItem.target = self
        appItem.submenu = appMenu
        main.addItem(appItem)

        // Help menu: one entry that opens our own Help window. (macOS keeps ⌘? for the Help menu itself.)
        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: MENU_HELP)
        let help = helpMenu.addItem(withTitle: String(format: MENU_HELP_ITEM_FORMAT, name),
                                       action: #selector(showHelp(_:)), keyEquivalent: KEY_NONE)
        help.target = self
        helpItem.submenu = helpMenu
        main.addItem(helpItem)
        NSApp.helpMenu = helpMenu
        return main
    }
}

/// Entry point. `@main` lets the entry point live in a file of any name.
@main
enum DaemonSlayerApp {
    /// NSApplication keeps only a weak reference to its delegate, so it is held here.
    private static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}
