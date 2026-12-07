# macOS support (unofficial)

Upstream installs only on Windows and Linux. These files cover the gaps on macOS.
They live in `macos/` and change nothing in the upstream scripts.

## What is here

| File | Purpose |
|------|---------|
| `install-macos.sh` | Copies the Snapmaker U1 profiles into `~/Library/Application Support/BambuStudio/system` and sets `print_host` / `host_type` on your Snapmaker printer presets. No `sudo`, does not touch `/Applications/BambuStudio.app`. `--dry-run` previews. |
| `find-u1.sh` | Finds the U1 again when its IP changes (matches its MAC address), updates `bridge_config.json` and restarts the bridge. Does nothing if the printer still answers. `--dry-run` previews. |
| `com.bambustudio.bridge.plist.template` | launchd agent template: starts the bridge at login and restarts it if it crashes. |

## Install

1. Install the Node dependencies for the bridge and copy `bridge-node/` somewhere permanent,
   for example `~/.local/share/BambuStudio-Bridge/bridge`, then run `npm install` there.
   Use the public registry if your npm is pointed at a private one:
   `npm install --registry=https://registry.npmjs.org/ --userconfig=/dev/null`
2. Quit Bambu Studio, then run `macos/install-macos.sh` (try `--dry-run` first).
3. Open Bambu Studio and add **Snapmaker U1** (Add/Remove printers). Quit it and run the script
   again so the new preset gets `print_host` patched. Presets that inherit from the system U1
   preset already pick it up.
4. Start the bridge at login. Fill in the template and load it:

   ```bash
   BRIDGE_DIR="$HOME/.local/share/BambuStudio-Bridge/bridge"
   NODE="$(command -v node)"        # with nvm, use its full path; launchd has a minimal PATH
   mkdir -p ~/Library/LaunchAgents ~/.config/BambuStudio-Bridge
   sed -e "s|__NODE__|$NODE|" -e "s|__BRIDGE_DIR__|$BRIDGE_DIR|" -e "s|__HOME__|$HOME|g" \
     macos/com.bambustudio.bridge.plist.template > ~/Library/LaunchAgents/com.bambustudio.bridge.plist
   launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.bambustudio.bridge.plist
   launchctl print gui/$(id -u)/com.bambustudio.bridge | grep -E "state|pid"
   ```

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

- Observed on macOS: Bambu Studio **02.09.02.62** shows "Unknown C++ exception" when you click Print
  (nothing reaches the bridge), while **2.8** prints through the bridge. Export G-code works on both.
- `install-macos.sh` and the launchd agent were used in that setup. `find-u1.sh --dry-run` was verified
  (it located the printer by MAC after its IP changed); applying it for real has not been exercised yet.
- This bridge does not ship the Fluidd front end, so the bridge page at `http://127.0.0.1:13628` has no
  file-upload page; upload through the printer's own web page or `POST /api/files/local`.
- A Bambu Studio update may overwrite the profiles; rerun `install-macos.sh` afterwards.
