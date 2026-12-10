import AppKit
import SwiftUI

// MARK: - Constants

private let WINDOW_TITLE = "Daemon Slayer"
private let WINDOW_AUTOSAVE_NAME = "MainWindow"
private let WINDOW_DEFAULT_WIDTH: CGFloat = 560
private let WINDOW_DEFAULT_HEIGHT: CGFloat = 600
private let WINDOW_MIN_WIDTH: CGFloat = 500
private let WINDOW_MIN_HEIGHT: CGFloat = 440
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
/// Page Up/Down keep this much of the previous page visible, for orientation.
private let PAGE_SCROLL_OVERLAP: CGFloat = 24

private let MENU_ABOUT_FORMAT = "About %@"
private let MENU_QUIT_FORMAT = "Quit %@"
private let MENU_HIDE_FORMAT = "Hide %@"
private let MENU_FILE = "File"
private let MENU_HIDE_OTHERS = "Hide Others"
private let MENU_SHOW_ALL = "Show All"
private let KEY_QUIT = "q"
private let KEY_HIDE = "h"
private let KEY_NONE = ""

/// AppKit lifecycle (rather than SwiftUI `App`) so the menu bar and window behaviour
/// can be controlled exactly on every macOS version from 11 onwards.
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private let store = Store()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = buildMenu()

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: WINDOW_DEFAULT_WIDTH, height: WINDOW_DEFAULT_HEIGHT),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = WINDOW_TITLE
        window.delegate = self
        // No maximise / zoom and no full screen.
        window.collectionBehavior = [.fullScreenNone]
        window.standardWindowButton(.zoomButton)?.isEnabled = false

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

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Every way of quitting (Close, Esc, Return, ⌘Q, the menu) ends up here: refused while a
    /// removal runs, so it can never be cut off halfway.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !store.isRemoving else { NSSound.beep(); return .terminateCancel }
        return .terminateNow
    }

    /// The red close button is blocked the same way.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !store.isRemoving else { NSSound.beep(); return false }
        return true
    }

    /// Keys handled for the main window, whatever control has keyboard focus:
    ///  • Esc quits (refused by applicationShouldTerminate during a removal);
    ///  • Page Up / Page Down / Home / End scroll the file list, no click into it needed.
    /// Left alone while a sheet is open on the window and in other windows (popovers, alerts),
    /// so those keep their normal behaviour, e.g. Esc closes them first.
    private func installKeyHandler() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self,
                  event.window === self.window,
                  self.window.attachedSheet == nil else { return event }
            // Page keys arrive with the Function flag set; ignore it but refuse real modifiers.
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard mods.isEmpty else { return event }
            switch event.keyCode {
            case KEY_CODE_ESCAPE:
                NSApp.terminate(nil)
                return nil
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

    private func buildMenu() -> NSMenu {
        let main = NSMenu()
        let name = ProcessInfo.processInfo.processName

        // The first menu is always shown under the app's name by macOS.
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: String(format: MENU_ABOUT_FORMAT, name),
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: KEY_NONE)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(format: MENU_QUIT_FORMAT, name),
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: KEY_QUIT)
        appItem.submenu = appMenu
        main.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: MENU_FILE)
        fileMenu.addItem(withTitle: String(format: MENU_HIDE_FORMAT, name),
                         action: #selector(NSApplication.hide(_:)), keyEquivalent: KEY_HIDE)
        let others = fileMenu.addItem(withTitle: MENU_HIDE_OTHERS,
                                      action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: KEY_HIDE)
        others.keyEquivalentModifierMask = [.command, .option]
        fileMenu.addItem(withTitle: MENU_SHOW_ALL,
                         action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: KEY_NONE)
        fileItem.submenu = fileMenu
        main.addItem(fileItem)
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
