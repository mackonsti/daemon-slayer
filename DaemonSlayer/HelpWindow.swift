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
import WebKit

// MARK: - Constants

/// Identity of the Help window (there is only ever one).
private let HELP_WINDOW_ID = "help"
private let HELP_WINDOW_TITLE_FORMAT = "%@ Help"
private let HELP_WINDOW_AUTOSAVE_NAME = "HelpWindow"
private let HELP_WINDOW_DEFAULT_WIDTH: CGFloat = 650
private let HELP_WINDOW_DEFAULT_HEIGHT: CGFloat = 640
private let HELP_WINDOW_MIN_WIDTH: CGFloat = 420
private let HELP_WINDOW_MIN_HEIGHT: CGFloat = 320

/// The bundled help page (Resources/Help.html).
private let HELP_RESOURCE_NAME = "Help"
private let HELP_RESOURCE_EXTENSION = "html"

/// Shown if the page is missing from the app bundle.
private let HELP_MISSING_HTML_FORMAT = "<html><body style=\"font-family:-apple-system\"><h1>%@ Help</h1><p>The bundled help file was not found.<br>Make sure Help.html is copied as a bundle resource.</p></body></html>"

/// Links to the web open in the user's browser; only the page's own links (to its sections) stay here.
private let HELP_EXTERNAL_SCHEMES: Set<String> = ["http", "https", "mailto"]

/// The Help window: one window showing the bundled HTML page. Created on first use, then reused.
final class HelpWindow: NSObject, WKNavigationDelegate {
    static let shared = HelpWindow()

    private var window: NSWindow?

    /// Is this event's window the Help window? (Used by the Escape handler in DaemonSlayerApp.swift.)
    func owns(_ candidate: NSWindow?) -> Bool { candidate != nil && candidate === window }

    func show() {
        if window == nil { window = makeWindow() }
        window?.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }

    private func makeWindow() -> NSWindow {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: HELP_WINDOW_DEFAULT_WIDTH, height: HELP_WINDOW_DEFAULT_HEIGHT),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        win.title = String(format: HELP_WINDOW_TITLE_FORMAT, APP_NAME)
        win.identifier = NSUserInterfaceItemIdentifier(HELP_WINDOW_ID)
        win.isReleasedWhenClosed = false   // closing only hides it; the next Help opens the same window
        win.isRestorable = false
        win.contentMinSize = NSSize(width: HELP_WINDOW_MIN_WIDTH, height: HELP_WINDOW_MIN_HEIGHT)

        let web = WKWebView()
        web.navigationDelegate = self
        if let page = Bundle.main.url(forResource: HELP_RESOURCE_NAME, withExtension: HELP_RESOURCE_EXTENSION) {
            // Read access to its folder lets the page load files next to it (images, styles).
            web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        } else {
            web.loadHTMLString(String(format: HELP_MISSING_HTML_FORMAT, APP_NAME), baseURL: nil)
        }
        win.contentView = web

        // First time: centred. Afterwards: where the user left it.
        win.center()
        _ = win.setFrameUsingName(HELP_WINDOW_AUTOSAVE_NAME)
        win.setFrameAutosaveName(HELP_WINDOW_AUTOSAVE_NAME)
        return win
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(), HELP_EXTERNAL_SCHEMES.contains(scheme) {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        } else {
            decisionHandler(.allow)
        }
    }
}
