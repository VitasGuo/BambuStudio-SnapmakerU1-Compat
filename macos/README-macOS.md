# macOS support (unofficial)

> **Compatibility: Bambu Studio 2.8.x only.** This has only been verified with Bambu Studio 2.8.x on macOS.
> Newer versions are not supported: with **02.09.02.62**, clicking Print shows
> "Unknown C++ exception" and nothing reaches the bridge. Install Bambu Studio 2.8.x before using these scripts,
> and turn off automatic updates so it does not move to a newer version.

Upstream installs only on Windows and Linux. These files cover the gaps on macOS.
They live in `macos/` and change nothing in the upstream scripts.

## What is here

| File | Purpose |
|------|---------|
| `install-macos.sh` | Installs the Snapmaker U1 profiles into the app's `Contents/Resources/profiles` (as upstream does), backing up the built-in Snapmaker A-series profiles first, and sets `print_host` / `host_type` on existing Snapmaker presets. Never uses `sudo`. `--dry-run` previews; `--user-dir` copies into the user data folder instead (does not touch the app, but Bambu Studio may keep showing only its built-in Snapmaker printers). |
| `find-u1.sh` | Finds the U1 again when its IP changes (matches its MAC address), updates `bridge_config.json` and restarts the bridge. Does nothing if the printer still answers. `--dry-run` previews. |
| `install-launchd.sh` | Installs, checks or removes the bridge as a launchd agent that starts at login and restarts on crash. |
| `com.bambustudio.bridge.plist.template` | Template the script fills in. |

## Install

1. Install the Node dependencies for the bridge and copy `bridge-node/` somewhere permanent,
   for example `~/.local/share/BambuStudio-Bridge/bridge`, then run `npm install` there.
   Use the public registry if your npm is pointed at a private one:
   `npm install --registry=https://registry.npmjs.org/ --userconfig=/dev/null`
2. Quit Bambu Studio, then run `macos/install-macos.sh` (try `--dry-run` first). If macOS refuses to let the script write into the app, allow your terminal under System Settings > Privacy & Security > App Management and run it again; the script prints the exact steps. The built-in Snapmaker profiles (A-series) are replaced by the U1 ones; a backup is kept in `~/Library/Application Support/BambuStudio/backup-profiles-*`.
3. Open Bambu Studio and add **Snapmaker U1** (Add/Remove printers). Quit it and run the script
   again so the new preset gets `print_host` patched. Presets that inherit from the system U1
   preset already pick it up.
4. Start the bridge at login (and restart it if it crashes):

   ```bash
   macos/install-launchd.sh               # install and start
   macos/install-launchd.sh --status      # check
   macos/install-launchd.sh --uninstall   # stop and remove (keeps config and logs)
   ```

   It finds `node` (>= 18) and the bridge folder itself; override with `--node PATH` and
   `--bridge-dir DIR`. It runs as you (never with sudo), refuses to start if port 13628 is already
   taken, and waits until the bridge is listening. The agent starts at **login**, not at boot. With nvm the
   node path is pinned to that version, so rerun the script if you remove it.
   `--print-plist` shows the generated plist without installing anything. The template
   (`com.bambustudio.bridge.plist.template`) can also be filled in by hand.

Do not run `install.sh` on macOS, and never with `sudo`: it creates root-owned files under
`~/.config`, which makes the bridge crash on start.

## When the printer's IP changes

```bash
macos/find-u1.sh --dry-run    # shows the new address
macos/find-u1.sh              # applies it and restarts the bridge
```

If your launchd label differs from the template's, set `U1_LAUNCHD_LABEL`. To match a different
printer, set `U1_MAC` (default: the author's U1). A DHCP reservation on your router avoids the issue.

## Status and known issues

- Observed on macOS (this is why only 2.8.x is supported): Bambu Studio **02.09.02.62** shows "Unknown C++ exception" when you click Print
  (nothing reaches the bridge), while **2.8** prints through the bridge. Export G-code works on both.
- `install-macos.sh` and the launchd agent (same plist, hand-filled) were used in that setup; `install-launchd.sh` itself was tested for plist rendering only (paths with spaces and `&`, error cases), not yet on a Mac. `find-u1.sh --dry-run` was verified
  (it located the printer by MAC after its IP changed); applying it for real has not been exercised yet.
- This bridge does not ship the Fluidd front end, so the bridge page at `http://127.0.0.1:13628` has no
  file-upload page; upload through the printer's own web page or `POST /api/files/local`.
- A Bambu Studio update overwrites the profiles inside the app; rerun `install-macos.sh` afterwards.
- Earlier versions of `install-macos.sh` copied only into the user data folder (`system/`). On a fresh machine Bambu Studio then listed only its built-in Snapmaker printers (A250) and not the U1, because it prefers the vendor files inside the app. The script now installs into the app, like upstream. The app-install mode has been tested in a sandbox (fake app and data folders) but not yet on a real Bambu Studio 2.8.x install.
