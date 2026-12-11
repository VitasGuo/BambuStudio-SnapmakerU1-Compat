#!/bin/bash
# Unofficial macOS port of the profile steps of upstream install.sh.
#
# Installs the Snapmaker U1 profiles where Bambu Studio reads them, like upstream's normal mode:
#   <app>/Contents/Resources/profiles   (replaces the built-in Snapmaker vendor files: A-series etc.)
# and clears the copy in the user data folder so the app rebuilds it from the bundle.
# Then sets print_host / host_type on any Snapmaker printer presets that already exist.
# The bridge itself is NOT installed here (see install-launchd.sh).
#
# Usage:  ./install-macos.sh [--dry-run] [--user-dir]
#   --dry-run   show what would change, change nothing
#   --user-dir  fallback: copy into ~/Library/Application Support/BambuStudio/system only.
#               Does not touch the app, but Bambu Studio may keep showing its built-in Snapmaker printers.
# Environment: U1_BAMBU_APP (default /Applications/BambuStudio.app), U1_DATA_DIR
#
# Never uses sudo. If macOS blocks writing into the app, the script says how to allow it.
set -euo pipefail

DRY=0; MODE=app
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --user-dir) MODE=user ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
    *) echo "Unknown option: $a (try --help)"; exit 1 ;;
  esac
done

PKG_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP="${U1_BAMBU_APP:-/Applications/BambuStudio.app}"
APP_PROFILES="$APP/Contents/Resources/profiles"
DATA_DIR="${U1_DATA_DIR:-$HOME/Library/Application Support/BambuStudio}"
BRIDGE_URL="http://127.0.0.1:13628"

die() { echo "Error: $*" >&2; exit 1; }
run() { if [ "$DRY" = 1 ]; then echo "  [dry-run] $*"; else "$@"; fi; }

[ "$(id -u)" -ne 0 ] || die "do not run with sudo: it would write into root's home and root-own your files."
[ -d "$PKG_DIR/Snapmaker" ] && [ -f "$PKG_DIR/Snapmaker.json" ] || die "Snapmaker/ or Snapmaker.json missing in $PKG_DIR"
[ -d "$DATA_DIR" ] || die "BambuStudio data folder not found: $DATA_DIR (launch Bambu Studio once first)"
command -v node >/dev/null || die "node not found in PATH"
if pgrep -x BambuStudio >/dev/null; then die "quit Bambu Studio first (Cmd+Q), then re-run."; fi

echo "[1/3] Installing Snapmaker U1 profiles (mode: $MODE)"
if [ "$MODE" = app ]; then
  [ -d "$APP_PROFILES" ] || die "app profiles folder not found: $APP_PROFILES (set U1_BAMBU_APP, or use --user-dir)"
  if [ "$DRY" = 0 ] && ! ( touch "$APP_PROFILES/.u1-write-test" 2>/dev/null && rm -f "$APP_PROFILES/.u1-write-test" ); then
    cat >&2 <<MSG
Error: cannot write into $APP_PROFILES

macOS protects apps from being modified. Allow your terminal app in
  System Settings > Privacy & Security > App Management
(then quit and reopen the terminal and rerun), or, if the app is owned by root, copy by hand:
  sudo cp -f "$PKG_DIR/Snapmaker.json" "$APP_PROFILES/Snapmaker.json"
  sudo rm -rf "$APP_PROFILES/Snapmaker" && sudo cp -R "$PKG_DIR/Snapmaker" "$APP_PROFILES/Snapmaker"
Or use --user-dir (does not touch the app, but the U1 may not appear).
MSG
    exit 1
  fi
  BK="$DATA_DIR/backup-profiles-$(date +%Y%m%d-%H%M%S)"
  echo "  Backing up the built-in Snapmaker profiles to: $BK"
  run mkdir -p "$BK"
  [ -e "$APP_PROFILES/Snapmaker.json" ] && run cp -f "$APP_PROFILES/Snapmaker.json" "$BK/"
  [ -d "$APP_PROFILES/Snapmaker" ] && run cp -R "$APP_PROFILES/Snapmaker" "$BK/"
  run rm -rf "$APP_PROFILES/Snapmaker" "$APP_PROFILES/Snapmaker.json"
  run cp -f  "$PKG_DIR/Snapmaker.json" "$APP_PROFILES/Snapmaker.json"
  run cp -R  "$PKG_DIR/Snapmaker"      "$APP_PROFILES/Snapmaker"
  echo "  Clearing the stale copy in the user data folder (the app rebuilds it from the bundle)"
  run rm -rf "$DATA_DIR/system/Snapmaker" "$DATA_DIR/system/Snapmaker.json"
  [ "$DRY" = 0 ] && echo "  Installed into: $APP_PROFILES ($(find "$APP_PROFILES/Snapmaker/machine" -name '*.json' | wc -l | tr -d ' ') machine files)"
  echo "  To restore the built-in Snapmaker profiles later: copy $BK back into $APP_PROFILES"
else
  echo "  --user-dir: copying into $DATA_DIR/system (the app may still prefer its built-in Snapmaker profiles)"
  run mkdir -p "$DATA_DIR/system"
  run rm -rf "$DATA_DIR/system/Snapmaker" "$DATA_DIR/system/Snapmaker.json"
  run cp -f  "$PKG_DIR/Snapmaker.json" "$DATA_DIR/system/Snapmaker.json"
  run cp -R  "$PKG_DIR/Snapmaker"      "$DATA_DIR/system/Snapmaker"
fi

echo "[2/3] Patching existing Snapmaker machine presets (print_host -> $BRIDGE_URL)"
COUNT=0
if [ -d "$DATA_DIR/user" ]; then
  while IFS= read -r -d '' f; do
    COUNT=$((COUNT+1))
    if [ "$DRY" = 1 ]; then echo "  [dry-run] would patch: $f"; continue; fi
    cp -n "$f" "$f.bak" 2>/dev/null || true
    PATCH_FILE="$f" BRIDGE_URL="$BRIDGE_URL" node -e '
      const fs=require("fs"); const p=process.env.PATCH_FILE, H=process.env.BRIDGE_URL;
      const j=JSON.parse(fs.readFileSync(p,"utf8")); let ch=false;
      if (j.print_host!==H){j.print_host=H;ch=true}
      if (j.host_type!=="octoprint"){j.host_type="octoprint";ch=true}
      if (j.print_host_webui!==H){j.print_host_webui=H;ch=true}
      if (ch){fs.writeFileSync(p,JSON.stringify(j,null,2));console.log("  patched: "+p)}
      else console.log("  already ok: "+p)'
  done < <(find "$DATA_DIR/user" -path "*/machine/*" -name "*Snapmaker*.json" -print0)
fi
[ "$COUNT" -eq 0 ] && echo "  No Snapmaker printer preset yet (normal on a fresh install)."

echo "[3/3] Done. Next:"
echo "  1. Open Bambu Studio > printer dropdown > Add/Remove printers > Snapmaker > Snapmaker U1 (pick the nozzle)."
echo "  2. Quit Bambu Studio and run this script again so the new preset gets print_host patched"
echo "     (a preset that inherits from the installed U1 profile already carries it)."
echo "  Bambu Studio updates overwrite the app's profiles; rerun this script after updating."
