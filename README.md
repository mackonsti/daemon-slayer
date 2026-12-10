# Daemon Slayer

A small SwiftUI app (macOS 11+) that lists launchd agents and daemons, and can unload / remove them in bulk. It is the visual equivalent of the original Terminal script `remove_agents.sh`.

## Build
- **Xcode 15.4:** open `DaemonSlayer.xcodeproj` and press Run.
- **Terminal:** `./git_build.sh` makes a clean, size-optimised, stripped, Universal (arm64 & x86_64) Release build at `build/Daemon Slayer.app`. `./build.sh debug` makes a Debug build.
- **Version and copyright** come from `Version.xcconfig` (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`, `COPYRIGHT`). Write values there without quote marks: xcconfig files keep quotes as part of the value.
- **No entitlements file is needed.** The application is not sandboxed and doesn't use the hardened runtime. Even with hardened runtime (needed for notarization) it would need no entitlements, because it controls other apps only by launching command-line tools.

## What it does
- The first launch opens the window centred on the screen under the mouse pointer. After that it reopens where the user left it, within fixed min/max size limits.
- Keyboard: Return or Esc quits (refused while a removal runs). Page Up, Page Down, Home and End scroll the list without clicking into it first.
- The list is scanned at launch and after every Remove. Switching back to the app re-scans only if the list is more than 120 seconds old (`REFRESH_MIN_INTERVAL_SECONDS` in `Store.swift`).
- Shows three sections: `~/Library/LaunchAgents`, `/Library/LaunchAgents` and `/Library/LaunchDaemons`.
- The dot on each row shows the job's state: green = running, yellow = loaded but idle, grey = not loaded.
  - ⚠️ means the job's executable is missing (most likely a leftover from an uninstalled app).
  - 🔒 marks `com.apple.*` jobs, which are protected and can't be selected.
- The ⓘ button shows details: the launchd state, PID, run count and last exit code, the keys that trigger the job, the executable, the app it belongs to and the code signature (signer, Team ID, whether the signature is valid).
- **Remove** unloads each selected job (`launchctl bootout`) and moves its plist to the Trash.
  - Items under `/Library` need one administrator password prompt for each Remove.
  - One item asks Remove/Cancel. More than one shows a stronger Yes/No warning instead. Exactly the items listed in the dialog are removed.
  - If one item fails, the others still go ahead. A summary then lists every problem with the file path and the reason.

## Safety guards
- Only regular `.plist` files directly inside the three folders are ever touched. `com.apple.*` jobs are refused.
- The app runs only `/bin/launchctl`, `/usr/bin/codesign` and `/usr/bin/osascript`, always with absolute paths, an argument list and a timeout.
- Root commands are built with every argument single-quoted. `mv -n` moves each file into a fresh private staging folder, the file is given back to the logged user as owner and the app then moves it to the Trash.
- Every move is checked afterwards and whether a job is still loaded is checked again with `launchctl print`.

## Restoring an item from the Trash
Plists from `/Library` arrive in the Trash owned by the user, not by root. To restore one:
```
sudo mv ~/.Trash/NAME.plist /Library/LaunchDaemons/
sudo chown root:wheel /Library/LaunchDaemons/NAME.plist
```
