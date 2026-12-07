#!/bin/bash
# Find the Snapmaker U1 on the local network and point the bridge at it.
#  - If the configured printer still answers, does nothing.
#  - Otherwise scans your Wi-Fi subnet for Moonraker hosts, prefers the one whose
#    MAC matches the U1, updates bridge_config.json (keeps a .bak) and restarts the bridge.
# Usage: ./find-u1.sh [--dry-run]     Override MAC: U1_MAC=aa:bb:.. ./find-u1.sh
set -uo pipefail

DRY=0; [ "${1:-}" = "--dry-run" ] && DRY=1
CFG="$HOME/.config/BambuStudio-Bridge/bridge_config.json"
LABEL="${U1_LAUNCHD_LABEL:-com.bambustudio.bridge}"
BRIDGE="http://127.0.0.1:13628/"
MAC="${U1_MAC:-8c:cd:fe:2d:dd:e7}"
IFACE="${U1_IFACE:-en0}"

command -v node >/dev/null || { echo "node not found in PATH"; exit 1; }
[ -f "$CFG" ] || { echo "Config not found: $CFG"; exit 1; }

norm_mac() { tr 'A-F' 'a-f' | sed -E 's/(^|:)0+([0-9a-f])/\1\2/g'; }
is_moonraker() { curl -s --max-time 2 "http://$1/server/info" 2>/dev/null | grep -q klippy; }
HOST="$(CFG="$CFG" node -e 'console.log(JSON.parse(require("fs").readFileSync(process.env.CFG,"utf8")).host||"")')"
WANT="$(echo "$MAC" | norm_mac)"

echo "Configured printer: ${HOST:-<none>}"
if [ -n "$HOST" ] && is_moonraker "$HOST"; then
  echo "Printer answers at $HOST. Nothing to change."
  curl -s -o /dev/null -w "Bridge UI: HTTP %{http_code}\n" --max-time 5 "$BRIDGE" || echo "Bridge UI not answering (try: launchctl kickstart -k gui/$(id -u)/$LABEL)"
  exit 0
fi
echo "Printer not answering at ${HOST:-?}. Scanning $IFACE subnet..."

read -r IP MASK <<<"$(ifconfig "$IFACE" 2>/dev/null | awk '/inet /{print $2, $4}')"
[ -n "${IP:-}" ] || { echo "No IPv4 address on $IFACE (Wi-Fi off? use U1_IFACE=...)"; exit 1; }
LIST="$(IP="$IP" MASK="$MASK" node -e '
  const toN=s=>s.split(".").reduce((a,b)=>a*256+(+b),0);
  const ip=toN(process.env.IP), m=parseInt(process.env.MASK,16)>>>0;
  const net=(ip&m)>>>0, bc=(net|(~m>>>0))>>>0;
  const out=[]; for(let n=net+1;n<bc&&out.length<1022;n++) if(n!==ip) out.push([n>>>24,(n>>>16)&255,(n>>>8)&255,n&255].join("."));
  console.log(out.join("\n"))')"
echo "Scanning $(echo "$LIST" | wc -l | tr -d ' ') addresses..."

HITS="$(echo "$LIST" | xargs -P 96 -I{} sh -c 'curl -s --max-time 1 "http://{}/server/info" 2>/dev/null | grep -q klippy && echo {}')"
[ -n "$HITS" ] || { echo "No Moonraker/Klipper printer found. Is the U1 powered on and on this Wi-Fi?"; exit 2; }

PICK=""; N=0
while read -r h; do
  [ -z "$h" ] && continue; N=$((N+1))
  m="$(arp -n "$h" 2>/dev/null | awk '{print $4}' | norm_mac)"
  echo "  found: $h  (MAC ${m:-unknown})"
  [ "$m" = "$WANT" ] && PICK="$h"
done <<<"$HITS"
[ -z "$PICK" ] && [ "$N" -eq 1 ] && PICK="$(echo "$HITS" | head -1)"
[ -n "$PICK" ] || { echo "Several printers found and none matches MAC $MAC. Re-run with U1_MAC=<your U1 MAC>."; exit 3; }

echo "Using: $PICK"
[ "$PICK" = "$HOST" ] && { echo "Same address as configured; the problem is not the IP."; exit 0; }
if [ "$DRY" = 1 ]; then echo "[dry-run] would set host to $PICK and restart the bridge"; exit 0; fi

cp -f "$CFG" "$CFG.bak"
CFG="$CFG" NEWHOST="$PICK" node -e '
  const fs=require("fs"),p=process.env.CFG; const j=JSON.parse(fs.readFileSync(p,"utf8"));
  j.host=process.env.NEWHOST; fs.writeFileSync(p,JSON.stringify(j,null,2))'
echo "Updated host in $CFG (backup: $CFG.bak)"
launchctl kickstart -k "gui/$(id -u)/$LABEL" 2>&1 || echo "Could not restart via launchd; restart the bridge manually."
sleep 3
curl -s -o /dev/null -w "Bridge UI: HTTP %{http_code}\n" --max-time 5 "$BRIDGE" || echo "Bridge UI not answering yet"
