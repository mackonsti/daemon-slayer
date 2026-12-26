# Daemon Slayer

A small SwiftUI tool (macOS 11+) that lists launchd agents and daemons and can unload / remove them in bulk. It is the visual equivalent of the original Terminal script `remove_agents.sh`. It also lists the apps that open at login and can take them off that list. On macOS 13+ it can show the background items that macOS has recorded, for information only.

## Build
- **Xcode 15.4 baseline:** open `DaemonSlayer.xcodeproj` and press Run.
- **Terminal use:** `./git_build.sh` makes a clean, size-optimised, stripped, Universal (arm64 & x86_64) Release build inside `DerivedData/…/Daemon Slayer.app`. `./git_build.sh debug` makes a Debug build.
- **GitHub Actions:** `.github/workflows/build.yml` builds the same Release on every push to `main`, on manual runs and on releases. The result is a DMG (`Daemon-Slayer-<version>-universal.dmg`) kept as a build artifact that is also attached to the release when one is created. Versions come from the release tag (`v1.2.0` → `1.2.0`) or from `Resources/Version.xcconfig` plus the commit (`1.1.1-dev-abc1234`). The shared `DaemonSlayer` scheme is in `DaemonSlayer.xcodeproj/xcshareddata/`.
- **Code-Signing:** builds are ad-hoc signed (no Apple Developer certificate), which is enough to run on any Mac. A copy downloaded from the internet is not notarized, so macOS blocks the first launch: open it once via System Settings → Privacy & Security → "Open Anyway" (macOS 11–12: System Preferences → Security & Privacy → General) or run `xattr -dr com.apple.quarantine "/Applications/Daemon Slayer.app"`.
- **The app's name** is never typed into the Swift code: `APP_NAME` in `DaemonSlayerApp.swift` reads it from the bundle (`CFBundleName`, filled by Xcode from `PRODUCT_NAME`) and all window titles, menus and password prompts use it. The staging folder (`~/Library/Application Support/<app name>/Staging`) uses it too.
- **Version & copyright** come from `Resources/Version.xcconfig` (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`, `COPYRIGHT`). Write values there without quote marks: xcconfig files keep quotes as part of the value.
- **Hardened runtime and entitlements:** the application is not sandboxed. It does use the hardened runtime (`ENABLE_HARDENED_RUNTIME`, one of the requirements for notarization), with a single entitlement in `Resources/DaemonSlayer.entitlements`: `com.apple.security.automation.apple-events`, needed by the AppleScript way of reading the login list and, on macOS 11–12, to select the Login Items tab. Removing files needs no entitlement. Don't add the App Sandbox: the application could not do its job inside it.

## What it does
- The first launch opens the window centred on the screen under the mouse pointer. After that it reopens where the user left it, within fixed min/max size limits.
- Keyboard: Return or Escape quits (refused while a removal runs or while the background items password dialog waits). If an ⓘ details bubble is open, the first Escape closes it; with text in the search field, Escape clears it instead. With a state filter chosen, the next Escape resets it to *All entries*. ⌘R refreshes the list. ⌘B shows the background items (macOS 13+). Return does nothing while a search is typed. Page Up, Page Down, Home and End scroll the list without clicking into it first (Home and End move the cursor only while the search field has text).
- The search field has the keyboard focus when the application starts, so typing searches at once.
- **Search** (the field under the title bar) filters all sections at once by file name or label (login applications by name). A collapsed section with matches opens by itself. A section's select-all box ticks only the matching rows.
- **State filter:** the button left of the search field (filter icon and the current choice) shows *All entries*, only the *Login items* (the Login Applications section) or only jobs in one state: *Running jobs*, *Loaded (idle)*, *Not loaded* or *Disabled jobs* (a checkmark marks the active choice). It works together with the search text: a row must match both. A disabled job is normally not loaded too, so it shows under both *Not loaded* and *Disabled jobs*. A job whose state is unknown shows under *All entries* only (and under *Disabled jobs* if it is disabled). The choices are the `FILTER_TITLE_…` constants and the `StateFilter` enum in `Store.swift`. Ticked jobs stay ticked when a filter hides them and Remove still acts on every ticked job (its confirmation lists all of them).
- **Refresh:** the circular arrow to the right of the search field and **Daemon Slayer → Refresh List Contents** (⌘R) read everything again. Both are greyed while the application is busy.
- The list is scanned at launch and after every Remove, Enable or Disable. Switching back to the application re-scans only if the list is more than 120 seconds old (`REFRESH_MIN_INTERVAL_SECONDS` in `Store.swift`).
- Shows **Login Applications** first (see below), then three job sections: `~/Library/LaunchAgents`, `/Library/LaunchAgents` and `/Library/LaunchDaemons`.
- The dot on each row shows the job's state: green = running, yellow = loaded but idle, grey = not loaded (launchd has not loaded it: disabled, stopped, added since login or unusable).
  - ⚠️ means something is wrong with the job: no Label, no program, a missing executable (most likely a leftover from an uninstalled app) or a Label already used by another file's loaded job (see below). Hover over it for the reason. A red ⛔ means the .plist can't be read at all.
  - 🚫 in red means the job is disabled in launchd (`launchctl disable` or System Settings → Login Items): it won't load until enabled again.
  - 🔒 marks `com.apple.*` jobs whose executable is really signed by Apple: they are protected and can't be selected. A `com.apple.*` name whose executable is *not* signed by Apple gets a ⚠ instead and can be removed (malware often borrows Apple's naming).
  - 🔒 + ⚠️ together mean an Apple-named job whose Apple-signed executable is a script interpreter (`INTERPRETER_NAMES` in `Models.swift`: `sh`, `bash`, `zsh`, `dash`, `ksh`, `csh`, `tcsh`, `python`, `python3`, `perl`, `ruby`, `php`, `tclsh`, `expect`, `swift`, `osascript`, `env`, `open`, `xcrun`). The signature only covers the interpreter, not the script or command it is given, so the job stays protected but flagged. The match is the executable's exact file name (so `AshBinary` is not `sh`; version tails like `python3.11` do match). Right-click → **Unlock job** (with a confirmation) makes just that one row removable and changeable, marked 🔓, until the application quits; **Lock again** reverses it. Genuine Apple jobs with ordinary programs can never be unlocked. Unlocking is only a flag inside the application and needs no password; acting on a `/Library` job still asks for the administrator password as usual. The confirmation dialog reuses the Remove dialog's file-name block. To treat more programs this way, add their names to `INTERPRETER_NAMES`.
  - <img src="Resources/eye-slash-red.svg" width="16" alt="eye-slash icon"> in red marks a **hidden** .plist: its name starts with a dot, so Finder does *not* show it, yet launchd still loads it. That's a known way for malware to hide; such entries deserve a closer look. They can be removed like any other entry and typing the dot in Search finds them (for example `.com`).
- The ⓘ button shows details: the .plist's owner, permissions, size and date, the launchd state, whether it is disabled, PID, run count and last exit code, the keys that trigger the job, the executable, the application it belongs to and the code signature (signer, Team ID, whether the signature is valid; see below). For big applications the ⓘ is replaced by a small spinner while the details are gathered, if that takes longer than `INFO_SPINNER_DELAY_SECONDS` (0.15 sec) in `ContentView.swift`.
  - **Signed by** shows the first certificate of the signature. It reads **Apple (…)**, for example *Apple (Software Signing)*, only when the program is proven to be Apple's own: certificate names alone can be faked. Mac App Store applications of other developers are not marked.
  - Behind the bubble, `codesign` runs one command after another on a background thread:

    | Program | `codesign` runs |
    |---|---|
    | Signed with a certificate (Apple or any developer) | 3: read the signature, test `anchor apple`, verify |
    | Ad-hoc signed (no signer) | 2: read and verify |
    | Not signed | 1: read |

  - The `anchor apple` test looks only at who signed the program (`--ignore-resources`), so it stays quick on big applications. Whether the files are intact is the **Signature valid** row. It reads *Not checked* if the verification takes longer than 20 sec (`CODESIGN_VERIFY_TIMEOUT_SECONDS` in `Inspector.swift`).
- **Help → Daemon Slayer Help** opens a window with the bundled page `Resources/Help.html` (a clickable contents list, light and dark mode; Escape closes it). Closing the main window quits the application even if Help is still open.
- **Daemon Slayer → Show Login Items & Extensions** (⇧⌘L), in the application menu, opens System Settings → General → Login Items on macOS 13+, where background items can be switched off. On macOS 11–12 it opens the Login Items tab of Users & Groups, which lists only apps. AppleScript selects the tab (`LOGIN_ITEMS_TAB_SCRIPT` in `DaemonSlayerApp.swift`); macOS asks once for permission to control System Preferences and if it is refused the pane opens on whatever tab it shows.
- **Daemon Slayer → Analyze Background Items** (⌘B, macOS 13+) shows the *Allow in the Background* list of System Settings → General → Login Items in a window of its own (`BackgroundItems.swift`). It is read only: nothing can be switched, removed or saved.
  - It runs `/usr/bin/sfltool dumpbtm` through the standard administrator password dialog, on every use. The application never sees the password. The text is read in memory and never written to disk.
  - **One row** is an application or developer with its items or a single item of an unidentified developer. Rows are sorted by name. A green dot means allowed; a grey dot with 🚫 means switched off in System Settings. ⓘ lists each item: type, switch, whether it affects all users, file, executable, developer and Team ID. **Reveal in Finder** shows the application or the item's file.
  - **What is read:** the dump's section for your account and the one for all users (UID -2). `developer` and `app` records only head a row; every other record is an item, matched to its head by `Parent Identifier`. The switch is the word `allowed` or `disallowed` in `Disposition`.
  - **The text has no documented format** (checked on macOS 14). Field names are matched in any letter case with surrounding spaces ignored. If a record lacks an expected line or records no longer start as expected, the window says the list can't be read instead of showing part of it. The expected names are constants at the top of `BackgroundItems.swift`.
  - **Limits:** a later macOS may record new kinds of entries, which would show as extra items. A row whose items have different switches shows as allowed (ⓘ shows each one).
  - The password dialog is given up after 300 sec (`ADMIN_TIMEOUT_SECONDS` in `Shell.swift`, shared with Remove, Enable and Disable). Until it is answered the window's **Close**, **Quit** and the menu item stay greyed: enter the password or press Cancel in the dialog. Logging out or shutting down is held back the same way.
  - **Removing something seen here:** if its file is a .plist in one of the three folders, remove or disable it in the main window. A single background entry can't be deleted.
- **Right-click a job → Enable / Disable** (one job at a time; the .plist stays where it is):
  - **Disable** stops the job now (`launchctl bootout`) and keeps it from starting again at login or restart (`launchctl disable`, which launchd remembers).
  - **Enable** reverses that and loads the job now from its .plist (`launchctl enable` + `bootstrap`), exactly as at login: a job with RunAtLoad or KeepAlive starts at once, a job with a trigger (schedule, watched path…) waits for it. Also offered for a job that is simply not loaded.
  - Agents need no password. System Daemons use the same administrator password dialog as Remove. The list re-scans afterwards and launchd is asked whether the change really took effect.
  - Jobs that can't be changed show two greyed lines instead: "Cannot change status:" and the reason (no Label, unreadable .plist, Apple job or Label already used by another file). On a protected Apple-named job that runs an interpreter, an **Unlock job** entry follows them (see above).
  - On macOS 13+, jobs that an application registered as a Login Item are also controlled by its switch in System Settings → Login Items, which can override this.
- **Two files with the same Label:** launchd loads one job per Label in each domain. The scan compares the `path` line of `launchctl print` with the file (`Scanner.otherFile`). A file whose Label was loaded from elsewhere shows as not loaded with a ⚠️ naming the other file.
  - Enable and Disable are greyed on it. `JobControl` checks again just before acting, in case the list is out of date.
  - Remove trashes only that file and does not unload the other job (`Scanner.labelOwner`).
  - While neither file is loaded there is nothing to compare, so neither is flagged.
- **Login Applications** is the *Open at Login* list of System Settings → General → Login Items & Extensions sorted by name:
  - Each row can only be ticked and removed (there is no right-click menu). Removing takes the application off the list: the application itself stays installed and nothing goes to the Trash. To add it again, use System Settings.
  - ⚠️ means the application no longer exists or sits outside `/Applications`, `/System/Applications` and `~/Applications` (`LOGIN_NORMAL_FOLDERS` in `LoginItems.swift`). The ⓘ button shows the name, path, "start hidden" setting, version, bundle ID and code signature. A broken signature shows only there.
  - The section has no launchd state, so it is hidden while a job state filter is chosen. The *Login items* filter shows it alone.
  - **Two ways to read and remove** (`LoginItems.swift`), either one or the other:
    - The native `LSSharedFileList` API is the default. It is fast and needs no permission. Apple has marked it "no longer supported" since macOS 10.11, yet it works on macOS 14 and 26.
    - **Daemon Slayer → Use AppleScript for Login Items** (a tick item) switches to AppleScript through System Events. macOS asks once for permission (System Settings → Privacy & Security → Automation). The choice is saved; `LOGIN_USE_SCRIPT_BY_DEFAULT` in `Store.swift` applies until one is made. `tccutil reset AppleEvents org.mackonsti.daemonslayer.app` resets the permission for testing.
  - After a removal the list is read again and every entry still listed is reported.
- **Remove** unloads each selected job (`launchctl bootout`) and moves its .plist to the Trash.
  - Items under `/Library` need one administrator password prompt for each Remove.
  - One item asks Remove/Cancel. More than one shows a stronger Yes/No warning instead. Exactly the items listed in the dialog are removed.
  - If one item fails, the others still go ahead. A summary then lists every problem with the file path and the reason.

## Safety guards
- Only `.plist` files (ordinary files, links or pipes; never folders, devices or sockets) directly inside the three folders are ever touched. Genuine Apple jobs (`com.apple.*` and signed by Apple) are refused unless you unlocked one that runs an interpreter.
- The application runs only `/bin/launchctl`, `/usr/bin/codesign` and `/usr/bin/osascript`, always with absolute paths, an argument list and a timeout. The one other tool, `/usr/bin/sfltool dumpbtm` (Analyze Background Items), is a fixed command run through the administrator step; it only reads.
- Login entries are removed only from the list, never from disk. With AppleScript the app's path or name is passed to the script as an argument, never written into it.
- Root commands are built with every argument single-quoted. `mv -n` never overwrites anything.
- A job is unloaded only after its .plist has left its folder, so a failed or cancelled removal leaves the job exactly as it was.
- Every move is checked afterwards and whether a job is still loaded is checked again with `launchctl print`.

## How `/Library` files reach the Trash (via staging folder)
Files in `/Library/LaunchAgents` and `/Library/LaunchDaemons` belong to root and the application itself never runs as root. So each Remove does this:
1. The application creates a new, empty folder that only the user can open (permissions `700`):
   `~/Library/Application Support/Daemon Slayer/Staging/<random UUID>/`
2. In the single administrator step, root moves each .plist into that folder (`mv -n`, never overwriting) and makes the user its owner (`chown -h`).
3. The application moves each file from there to the Trash with the normal macOS Trash function, the same one the Finder uses, then deletes the UUID folder with `rmdir`. That only works on an empty folder, so a file can never be deleted by accident.

The UUID folder normally exists for a few seconds only. A file stays in it only if it could not be moved to the Trash; the summary then gives its exact path.

**Leftover `.plist` files:** If the application is quit or crashes after root moved a plist out but before it reached the Trash, the file is still in a UUID folder. At the next launch, once the list has loaded, every file found in `Staging` is moved to the Trash under its original name, the emptied UUID folders are removed and (only if something was moved) a Trash sound plays: the first of `move to trash`, `drag to trash`, `empty trash` found inside the system's CoreAudio component, else the system sound Sosumi (`STAGING_TRASHED_SOUND_FILES` and `STAGING_TRASHED_FALLBACK_SOUND_NAME` in `Store.swift`). Files that can't be moved stay and are tried again next time. The check can be switched off by commenting out one line, marked with a banner in `Store.swift`.

**Why not in `/tmp`?** Folder `/tmp` is shared by every user and process on the Mac, so files root drops there are easier for other software to interfere with. A folder inside the user's home, with permissions `700`, is private to that user.

## Resetting the app's settings and permissions
For testing or to start over. Quit Daemon Slayer first; neither command needs `sudo`.

To forget the saved settings: the window positions and sizes (main and Help windows) and the chosen way of reading the login list:
```
defaults delete org.mackonsti.daemonslayer.app
```

To forget the Automation permissions (System Events and, on macOS 11–12, System Preferences), so that macOS asks again the next time they are needed:
```
tccutil reset AppleEvents org.mackonsti.daemonslayer.app
```

## Restoring an item from the Trash
Plists from `/Library` arrive in the Trash owned by the user, not by root. To restore one:
```
sudo mv ~/.Trash/NAME.plist /Library/LaunchDaemons/
sudo chown root:wheel /Library/LaunchDaemons/NAME.plist
```
