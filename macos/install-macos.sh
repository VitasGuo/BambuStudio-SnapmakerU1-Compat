#!/bin/bash
# Unofficial macOS port of install.sh steps 2-6 (profiles + print_host patch).
# Does NOT touch /Applications/BambuStudio.app, does NOT use sudo.
# The bridge itself is NOT installed here (run it via launchd / start-bridge.sh).
#
# Usage:  ./install-macos.sh            (profiles; patches any existing U1 printer presets)
#         ./install-macos.sh --dry-run  (show what would change, change nothing)
set -euo pipefail

DRY=0; [ "${1:-}" = "--dry-run" ] && DRY=1
PKG_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DATA_DIR="$HOME/Library/Application Support/BambuStudio"
BRIDGE_URL="http://127.0.0.1:13628"

run() { if [ "$DRY" = 1 ]; then echo "  [dry-run] $*"; else "$@"; fi; }

[ -d "$PKG_DIR/Snapmaker" ] && [ -f "$PKG_DIR/Snapmaker.json" ] || { echo "Snapmaker/ or Snapmaker.json missing next to this script"; exit 1; }
[ -d "$DATA_DIR" ] || { echo "BambuStudio data folder not found: $DATA_DIR (launch Bambu Studio once first)"; exit 1; }
command -v node >/dev/null || { echo "node not found in PATH"; exit 1; }
if pgrep -x BambuStudio >/dev/null; then echo "Quit Bambu Studio first, then re-run."; exit 1; fi

echo "[1/3] Installing Snapmaker profiles into: $DATA_DIR/system"
run mkdir -p "$DATA_DIR/system"
run rm -rf "$DATA_DIR/system/Snapmaker" "$DATA_DIR/system/Snapmaker.json"
run cp -f  "$PKG_DIR/Snapmaker.json" "$DATA_DIR/system/Snapmaker.json"
run cp -rf "$PKG_DIR/Snapmaker"      "$DATA_DIR/system/Snapmaker"

echo "[2/3] Patching Snapmaker machine presets (print_host -> $BRIDGE_URL)"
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
[ "$COUNT" -eq 0 ] && echo "  No Snapmaker printer preset yet. Add the printer in Bambu Studio, quit it, then re-run this script."

echo "[3/3] Done."
echo "Next: open Bambu Studio -> Add Printer -> Snapmaker -> Snapmaker U1 -> pick nozzle."
echo "      Then quit the app and run this script again so the new preset gets print_host patched."
