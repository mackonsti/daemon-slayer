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

// MARK: - Constants

// Row titles in the ⓘ popover
private let ROW_LABEL          = "Label"
private let ROW_FILE           = "File"
private let ROW_OWNER_MODE     = "Owner / Mode"
private let ROW_SIZE           = "Size"
private let ROW_MODIFIED       = "Modified"
private let ROW_DOMAIN         = "Domain"
private let ROW_STATE          = "State"
private let ROW_DISABLED       = "Disabled"
private let ROW_PID            = "PID"
private let ROW_RUNS           = "Runs"
private let ROW_LAST_EXIT      = "Last exit"
private let ROW_RUN_AT_LOAD    = "RunAtLoad"
private let ROW_KEEP_ALIVE     = "KeepAlive"
private let ROW_TRIGGER        = "Trigger"
private let ROW_EXECUTABLE     = "Executable"
private let ROW_ARGUMENTS      = "Arguments"
private let ROW_ASSOCIATED_APP = "Associated to"
private let ROW_PART_OF_APP    = "Part of"
private let ROW_BUNDLE_ID      = "Bundle ID"
private let ROW_SIGNATURE      = "Signature"
private let ROW_SIGNED_BY      = "Signed by"
private let ROW_TEAM_ID        = "Team ID"
private let ROW_CODE_ID        = "Code ID"
private let ROW_SIGNATURE_OK   = "Signature valid"
private let ROW_LOGIN_NAME     = "Name"
private let ROW_START_HIDDEN   = "Start hidden"
private let ROW_VERSION        = "Version"

// Values
private let VALUE_NONE                = "—"
private let VALUE_UNKNOWN             = "?"
private let VALUE_YES                 = "Yes"
private let VALUE_NO                  = "No"
private let VALUE_NOT_LOADED          = "Not loaded (in launchd)"
private let VALUE_DISABLED            = "Yes — launchd will not load it until it is enabled again"
private let VALUE_NOT_SIGNED          = "Not signed"
private let VALUE_ADHOC_SIGNED        = "Ad-hoc (no developer identity)"
private let VALUE_APPLE_SIGNER_FORMAT = "Apple (%@)"   // e.g. "Apple (Software Signing)"
private let VALUE_INVALID_FORMAT      = "No — %@"
private let VALUE_NOT_CHECKED         = "Not checked (takes way too long)"
private let OWNER_MODE_FORMAT         = "%@ / %@"
private let APP_NAME_VERSION_FORMAT   = "%@ %@"
private let OCTAL_RADIX               = 8
private let ARGUMENT_SEPARATOR        = " "
private let LIST_SEPARATOR            = ", "

// launchctl print keys
private let LAUNCHCTL_KEY_STATE     = "state"
private let LAUNCHCTL_KEY_PID       = "pid"
private let LAUNCHCTL_KEY_RUNS      = "runs"
private let LAUNCHCTL_KEY_LAST_EXIT = "last exit code"

// App bundle detection
private let APP_BUNDLE_MARKER = ".app/"
private let APP_BUNDLE_EXTENSION = ".app"
private let BUNDLE_KEY_SHORT_VERSION = "CFBundleShortVersionString"

// codesign
private let CODESIGN_DISPLAY_ARGS                          = ["-dvv"]
private let CODESIGN_VERIFY_ARGS                           = ["--verify", "--strict"]
private let CODESIGN_DISPLAY_TIMEOUT_SECONDS: TimeInterval = 10
private let CODESIGN_VERIFY_TIMEOUT_SECONDS: TimeInterval  = 20
private let CODESIGN_NOT_SIGNED_MARKER                     = "not signed"
private let CODESIGN_PREFIX_AUTHORITY                      = "Authority="
private let CODESIGN_PREFIX_TEAM                           = "TeamIdentifier="
private let CODESIGN_PREFIX_IDENTIFIER                     = "Identifier="

/// Gathers the details shown in the ⓘ popover. Runs off the main thread.
struct ItemDetails {
    var rows: [(String, String)] = []
    var warnings: [String] = []
}

enum Inspector {
    static func details(for item: LaunchItem) -> ItemDetails {
        var d = ItemDetails()
        let fm = FileManager.default

        // --- plist file
        d.rows.append((ROW_LABEL, item.label ?? VALUE_NONE))
        d.rows.append((ROW_FILE, item.url.path))
        if let attrs = try? fm.attributesOfItem(atPath: item.url.path) {
            let owner = attrs[.ownerAccountName] as? String ?? VALUE_UNKNOWN
            let perms = (attrs[.posixPermissions] as? Int).map { String($0, radix: OCTAL_RADIX) } ?? VALUE_UNKNOWN
            d.rows.append((ROW_OWNER_MODE, String(format: OWNER_MODE_FORMAT, owner, perms)))
            if let size = attrs[.size] as? NSNumber {
                // e.g. "512 bytes", or "2 KB (1,834 bytes)"
                let f = ByteCountFormatter()
                f.countStyle = .file
                f.includesActualByteCount = true
                d.rows.append((ROW_SIZE, f.string(fromByteCount: size.int64Value)))
            }
            if let m = attrs[.modificationDate] as? Date {
                d.rows.append((ROW_MODIFIED, DateFormatter.localizedString(from: m, dateStyle: .medium, timeStyle: .short)))
            }
        }
        d.warnings = item.warnings

        // --- launchd runtime
        d.rows.append((ROW_DOMAIN, item.category.launchDomain))
        if item.labelOwner != nil {   // launchd's facts under this Label are about the other file
            d.rows.append((ROW_STATE, VALUE_NOT_LOADED))
        } else if let label = item.label {
            let r = Scanner.printService(label: label, domain: item.category.launchDomain)
            if r.status == 0 {
                d.rows.append((ROW_STATE, Scanner.value(of: LAUNCHCTL_KEY_STATE, in: r.stdout) ?? item.state.description))
                if let pid = Scanner.value(of: LAUNCHCTL_KEY_PID, in: r.stdout) { d.rows.append((ROW_PID, pid)) }
                if let runs = Scanner.value(of: LAUNCHCTL_KEY_RUNS, in: r.stdout) { d.rows.append((ROW_RUNS, runs)) }
                if let exit = Scanner.value(of: LAUNCHCTL_KEY_LAST_EXIT, in: r.stdout) { d.rows.append((ROW_LAST_EXIT, exit)) }
            } else {
                d.rows.append((ROW_STATE, VALUE_NOT_LOADED))
            }
        }
        if item.isDisabled { d.rows.append((ROW_DISABLED, VALUE_DISABLED)) }
        if let v = item.runAtLoad { d.rows.append((ROW_RUN_AT_LOAD, v ? VALUE_YES : VALUE_NO)) }
        if let v = item.keepAlive { d.rows.append((ROW_KEEP_ALIVE, v)) }
        if let v = item.schedule { d.rows.append((ROW_TRIGGER, v)) }

        // --- binary
        guard let program = item.program else { return d }
        d.rows.append((ROW_EXECUTABLE, program))
        if item.arguments.count > 1 {
            d.rows.append((ROW_ARGUMENTS, item.arguments.dropFirst().joined(separator: ARGUMENT_SEPARATOR)))
        }
        if !item.associatedBundleIDs.isEmpty {
            d.rows.append((ROW_ASSOCIATED_APP, item.associatedBundleIDs.joined(separator: LIST_SEPARATOR)))
        }
        guard !LaunchItem.isProgramMissing(program) else { return d }   // checked live (background thread)

        // Enclosing .app bundle, if any
        if let range = program.range(of: APP_BUNDLE_MARKER, options: .backwards) {
            let appPath = String(program[..<range.lowerBound]) + APP_BUNDLE_EXTENSION
            if let b = Bundle(path: appPath) {
                let name = (appPath as NSString).lastPathComponent
                let ver = b.infoDictionary?[BUNDLE_KEY_SHORT_VERSION] as? String ?? VALUE_UNKNOWN
                d.rows.append((ROW_PART_OF_APP, String(format: APP_NAME_VERSION_FORMAT, name, ver)))
                if let id = b.bundleIdentifier { d.rows.append((ROW_BUNDLE_ID, id)) }
            }
        }

        appendSignature(of: program, to: &d)
        return d
    }

    /// Details of one "Open at Login" application.
    static func details(for login: LoginItem) -> ItemDetails {
        var d = ItemDetails()
        d.warnings = login.warnings
        d.rows.append((ROW_LOGIN_NAME, login.name))
        d.rows.append((ROW_FILE, login.path.isEmpty ? VALUE_UNKNOWN : login.path))
        d.rows.append((ROW_START_HIDDEN, login.isHidden ? VALUE_YES : VALUE_NO))
        guard login.exists else { return d }
        if let b = Bundle(path: login.path) {
            d.rows.append((ROW_VERSION, b.infoDictionary?[BUNDLE_KEY_SHORT_VERSION] as? String ?? VALUE_UNKNOWN))
            if let id = b.bundleIdentifier { d.rows.append((ROW_BUNDLE_ID, id)) }
        }
        appendSignature(of: login.path, to: &d)
        return d
    }

    /// Code signature rows (codesign prints its details on stderr).
    private static func appendSignature(of program: String, to d: inout ItemDetails) {
        let cs = Shell.run(TOOL_CODESIGN, CODESIGN_DISPLAY_ARGS + [program], timeout: CODESIGN_DISPLAY_TIMEOUT_SECONDS)
        let csText = cs.stderr
        if cs.status != 0 {
            d.rows.append((ROW_SIGNATURE, csText.contains(CODESIGN_NOT_SIGNED_MARKER)
                           ? VALUE_NOT_SIGNED
                           : csText.trimmingCharacters(in: .whitespacesAndNewlines)))
        } else {
            let lines = csText.split(separator: "\n").map(String.init)
            let authorities = lines.filter { $0.hasPrefix(CODESIGN_PREFIX_AUTHORITY) }
                                   .map { String($0.dropFirst(CODESIGN_PREFIX_AUTHORITY.count)) }
            if let first = authorities.first {
                // "Apple" only if proven: anyone can give their own certificate Apple's names.
                // The files inside are verified for the "Signature" row below.
                let isApple = Scanner.appleSignatureTest(program, signerOnly: true).status == 0
                d.rows.append((ROW_SIGNED_BY, isApple ? String(format: VALUE_APPLE_SIGNER_FORMAT, first) : first))
            }
            if let team = lines.first(where: { $0.hasPrefix(CODESIGN_PREFIX_TEAM) })?.dropFirst(CODESIGN_PREFIX_TEAM.count) {
                d.rows.append((ROW_TEAM_ID, String(team)))
            }
            if let ident = lines.first(where: { $0.hasPrefix(CODESIGN_PREFIX_IDENTIFIER) })?.dropFirst(CODESIGN_PREFIX_IDENTIFIER.count) {
                d.rows.append((ROW_CODE_ID, String(ident)))
            }
            if authorities.isEmpty { d.rows.append((ROW_SIGNATURE, VALUE_ADHOC_SIGNED)) }
            let verify = Shell.run(TOOL_CODESIGN, CODESIGN_VERIFY_ARGS + [program], timeout: CODESIGN_VERIFY_TIMEOUT_SECONDS)

            // A very large application can exceed the time limit: that says nothing about its signature
            d.rows.append((ROW_SIGNATURE_OK, verify.status == 0 ? VALUE_YES
                : verify.timedOut ? VALUE_NOT_CHECKED : String(format: VALUE_INVALID_FORMAT, verify.output)))
        }
    }
}
