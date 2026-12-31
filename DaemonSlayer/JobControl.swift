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

// launchctl subcommands
private let LAUNCHCTL_ENABLE      = "enable"
private let LAUNCHCTL_DISABLE     = "disable"
private let LAUNCHCTL_BOOTSTRAP   = "bootstrap"
private let LAUNCHCTL_BOOTOUT     = "bootout"
private let LAUNCHCTL_PRINT       = "print"
private let SERVICE_TARGET_FORMAT = "%@/%@"  // <domain>/<label>

// Root script for daemons (every argument single-quoted with Shell.quote)
private let SCRIPT_PATH_EXPORT    = "export PATH=/usr/bin:/bin:/usr/sbin:/sbin"
private let SCRIPT_LINE_SEPARATOR = "\n"
private let SCRIPT_ARG_SEPARATOR  = " "
private let SCRIPT_QUIET_SUFFIX   = " >/dev/null 2>&1"

/// Load only if launchd does not have it already: `print` fails → `bootstrap` runs.
private let SCRIPT_LOAD_IF_NEEDED_FORMAT = "%@ || %@"   // print-cmd || bootstrap-cmd
private let SCRIPT_EXIT = "exit 0"   // the app checks the outcome itself, with launchctl

// Password dialog text
private let ADMIN_PROMPT_ENABLE_FORMAT  = "%@ needs your administrator password to enable the entry: %@."  // app name, label
private let ADMIN_PROMPT_DISABLE_FORMAT = "%@ needs your administrator password to disable the entry: %@."  // app name, label

// Messages shown to the user
private let MSG_NO_LABEL                  = "No \"Label\" key found: launchd cannot enable or disable this job."
private let MSG_ADMIN_CANCELLED           = "Cancelled at the administrator password prompt. Nothing was changed."
private let MSG_ADMIN_FAILED_FORMAT       = "Administrator step failed: %@"
private let MSG_ENABLE_FAILED             = "Could not enable this job: launchd still lists it as disabled."
private let MSG_DISABLE_FAILED            = "Could not disable this job: launchd does not list it as disabled."
private let MSG_ENABLED_NOT_LOADED_FORMAT = "Enabled (it will load at the next login/restart) but it could not be started now%@."
private let MSG_DISABLED_STILL_RUNNING    = "Disabled (it will not start at the next login/restart) but it could not be stopped now."
private let MSG_OTHER_FILE_FORMAT         = "System launchd works by Label and the job loaded under this one comes from another file: %@"
private let MSG_DETAIL_FORMAT             = ": %@"

/// Enables or disables one job in launchd. The plist itself is never touched.
///  • Disable: `launchctl disable` (remembered across logins and restarts) + `bootout` (stops it now).
///  • Enable:  `launchctl enable` + `bootstrap` from its plist (loads it now, exactly as at login:
///    jobs with RunAtLoad/KeepAlive start at once, triggered jobs wait for their trigger).
/// Agents live in the user's own GUI domain, so they need no password; daemons go through the
/// same administrator dialog as Remove (Shell.runAsAdmin). The result is checked with launchctl.
enum JobControl {
    /// Returns nil when the job ended up as requested, otherwise the problem.
    static func set(_ item: LaunchItem, enabled: Bool) -> RemovalIssue? {
        func issue(_ reason: String, partial: Bool = false) -> RemovalIssue {
            .init(path: item.url.path, reason: reason, partial: partial)
        }
        if let problem = Remover.validate(item) { return issue(problem) }
        guard let label = item.label else { return issue(MSG_NO_LABEL) }

        // launchctl acts on the Label, so it would hit the other file's job. The menu already greys
        // this out; this covers a file that lost its Label to another one since the last scan.
        if let other = Scanner.labelOwner(of: item) { return issue(String(format: MSG_OTHER_FILE_FORMAT, other)) }

        let domain = item.category.launchDomain
        let target = String(format: SERVICE_TARGET_FORMAT, domain, label)
        var loadOutput = ""

        switch item.category {
        case .userAgents, .systemAgents:
            if enabled {
                _ = Shell.run(TOOL_LAUNCHCTL, [LAUNCHCTL_ENABLE, target])
                if !Scanner.isLoaded(label: label, domain: domain) {
                    loadOutput = Shell.run(TOOL_LAUNCHCTL, [LAUNCHCTL_BOOTSTRAP, domain, item.url.path]).output
                }
            } else {
                _ = Shell.run(TOOL_LAUNCHCTL, [LAUNCHCTL_DISABLE, target])
                if Scanner.isLoaded(label: label, domain: domain) {
                    _ = Shell.run(TOOL_LAUNCHCTL, [LAUNCHCTL_BOOTOUT, target])
                }
            }
        case .systemDaemons:
            let r = Shell.runAsAdmin(daemonScript(target: target, plist: item.url.path, enabled: enabled),
                        prompt: String(format: enabled ? ADMIN_PROMPT_ENABLE_FORMAT : ADMIN_PROMPT_DISABLE_FORMAT, APP_NAME, label))
            if Shell.wasCancelled(r) { return issue(MSG_ADMIN_CANCELLED) }
            if r.status != 0 { return issue(String(format: MSG_ADMIN_FAILED_FORMAT, r.output)) }
        }

        // Check what launchd now says, rather than trusting exit codes.
        let isDisabled = Scanner.disabledLabels(domain: domain).contains(label)
        let isLoaded = Scanner.isLoaded(label: label, domain: domain)
        if enabled {
            if isDisabled { return issue(MSG_ENABLE_FAILED) }
            if !isLoaded {
                let detail = loadOutput.isEmpty ? "" : String(format: MSG_DETAIL_FORMAT, loadOutput)
                return issue(String(format: MSG_ENABLED_NOT_LOADED_FORMAT, detail), partial: true)
            }
        } else {
            if !isDisabled { return issue(MSG_DISABLE_FAILED) }
            if isLoaded { return issue(MSG_DISABLED_STILL_RUNNING, partial: true) }
        }
        return nil
    }

    /// Root script for a daemon in the system domain.
    static func daemonScript(target: String, plist: String, enabled: Bool) -> String {
        func cmd(_ args: [String]) -> String {
            ([TOOL_LAUNCHCTL] + args).map(Shell.quote).joined(separator: SCRIPT_ARG_SEPARATOR)
        }
        var lines = [SCRIPT_PATH_EXPORT]
        if enabled {
            lines.append(cmd([LAUNCHCTL_ENABLE, target]))
            let isLoaded = cmd([LAUNCHCTL_PRINT, target]) + SCRIPT_QUIET_SUFFIX
            lines.append(String(format: SCRIPT_LOAD_IF_NEEDED_FORMAT, isLoaded,
                                cmd([LAUNCHCTL_BOOTSTRAP, LAUNCH_DOMAIN_SYSTEM, plist])))
        } else {
            lines.append(cmd([LAUNCHCTL_DISABLE, target]))
            lines.append(cmd([LAUNCHCTL_BOOTOUT, target]) + SCRIPT_QUIET_SUFFIX)
        }
        lines.append(SCRIPT_EXIT)
        return lines.joined(separator: SCRIPT_LINE_SEPARATOR)
    }
}
