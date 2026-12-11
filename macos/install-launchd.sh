#!/bin/bash
# Run the Snapmaker U1 bridge as a macOS LaunchAgent: starts at login, restarts if it crashes.
#
# Usage:
#   ./install-launchd.sh                    install (or reinstall) and start
#   ./install-launchd.sh --status           show whether it is running
#   ./install-launchd.sh --uninstall        stop and remove the agent (keeps your config and logs)
#   ./install-launchd.sh --print-plist      render the plist to stdout, install nothing
# Options (with install / --print-plist):
#   --bridge-dir DIR   folder containing server.js (default: ~/.local/share/BambuStudio-Bridge/bridge,
#                      else ../bridge-node in this repo)
#   --node PATH        node binary to use (default: node from PATH, must be >= 18)
# Environment: U1_LAUNCHD_LABEL overrides the agent label (default com.bambustudio.bridge).
#
# Runs as you. Never use sudo: it creates root-owned files under ~/.config and the bridge then crashes.
set -euo pipefail

LABEL="${U1_LAUNCHD_LABEL:-com.bambustudio.bridge}"
PORT=13628
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TEMPLATE="$SCRIPT_DIR/com.bambustudio.bridge.plist.template"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DATA_DIR="$HOME/.config/BambuStudio-Bridge"
DOMAIN="gui/$(id -u)"

ACTION=install; BRIDGE_DIR=""; NODE_BIN=""
while [ $# -gt 0 ]; do
  case "$1" in
    --status) ACTION=status ;;
    --uninstall) ACTION=uninstall ;;
    --print-plist) ACTION=print ;;
    --bridge-dir) BRIDGE_DIR="${2:?--bridge-dir needs a value}"; shift ;;
    --node) NODE_BIN="${2:?--node needs a value}"; shift ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1 (try --help)"; exit 1 ;;
  esac
  shift
done

die() { echo "Error: $*" >&2; exit 1; }

if [ "$ACTION" != print ]; then
  [ "$(uname)" = "Darwin" ] || die "this script is for macOS (launchd)."
fi
[ "$(id -u)" -ne 0 ] || die "do not run as root or with sudo."

agent_pid() { launchctl print "$DOMAIN/$LABEL" 2>/dev/null | awk '/^[[:space:]]*pid = /{print $3; exit}'; }
agent_state() { launchctl print "$DOMAIN/$LABEL" 2>/dev/null | awk -F' = ' '/^[[:space:]]*state = /{print $2; exit}'; }
port_listeners() { lsof -nP -iTCP:"$PORT" -sTCP:LISTEN -t 2>/dev/null || true; }

if [ "$ACTION" = status ]; then
  if [ -z "$(agent_state)" ]; then echo "Agent $LABEL is not loaded."; else
    echo "Agent $LABEL: state=$(agent_state) pid=$(agent_pid)"; fi
  L="$(port_listeners)"; echo "Listening on $PORT: ${L:-nothing}"
  [ -f "$DATA_DIR/bridge.log" ] && { echo "--- last log lines"; tail -n 5 "$DATA_DIR/bridge.log"; }
  exit 0
fi

if [ "$ACTION" = uninstall ]; then
  launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
  rm -f "$PLIST"
  echo "Removed $LABEL. Config and logs in $DATA_DIR were left in place."
  exit 0
fi

# ---- install / print-plist ----
if [ -z "$NODE_BIN" ]; then NODE_BIN="$(command -v node || true)"; fi
[ -n "$NODE_BIN" ] && [ -x "$NODE_BIN" ] || die "node not found. Install Node.js >= 18 or pass --node /path/to/node."
NODE_BIN="$(cd "$(dirname "$NODE_BIN")" && pwd)/$(basename "$NODE_BIN")"
MAJOR="$("$NODE_BIN" -p 'process.versions.node.split(".")[0]')"
[ "$MAJOR" -ge 18 ] || die "node $MAJOR is too old; the bridge needs >= 18."
case "$NODE_BIN" in */.nvm/*) echo "Note: node comes from nvm ($NODE_BIN). If you remove that node version, rerun this script." ;; esac

if [ -z "$BRIDGE_DIR" ]; then
  for d in "$HOME/.local/share/BambuStudio-Bridge/bridge" "$SCRIPT_DIR/../bridge-node"; do
    [ -f "$d/server.js" ] && { BRIDGE_DIR="$(cd "$d" && pwd)"; break; }
  done
fi
[ -n "$BRIDGE_DIR" ] && [ -f "$BRIDGE_DIR/server.js" ] || die "server.js not found. Pass --bridge-dir DIR."
BRIDGE_DIR="$(cd "$BRIDGE_DIR" && pwd)"
[ -f "$TEMPLATE" ] || die "template missing: $TEMPLATE"

render() {
  TEMPLATE="$TEMPLATE" NODE_BIN="$NODE_BIN" BRIDGE_DIR="$BRIDGE_DIR" HOME_DIR="$HOME" LABEL="$LABEL" \
  "$NODE_BIN" -e '
    const fs=require("fs"), e=process.env;
    const esc=s=>s.replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;");
    let t=fs.readFileSync(e.TEMPLATE,"utf8");
    for (const [k,v] of [["__NODE__",e.NODE_BIN],["__BRIDGE_DIR__",e.BRIDGE_DIR],["__HOME__",e.HOME_DIR],["com.bambustudio.bridge",e.LABEL]])
      t=t.split(k).join(esc(v));
    process.stdout.write(t)'
}

if [ "$ACTION" = print ]; then render; exit 0; fi

[ -d "$BRIDGE_DIR/node_modules/express" ] || die "dependencies missing. Run: cd \"$BRIDGE_DIR\" && npm install
(if npm is pointed at a private registry: npm install --registry=https://registry.npmjs.org/ --userconfig=/dev/null)"

mkdir -p "$DATA_DIR" "$HOME/Library/LaunchAgents"
[ -w "$DATA_DIR" ] || die "$DATA_DIR is not writable by you (root-owned?). Fix: sudo chown -R \"\$(id -u):\$(id -g)\" \"$DATA_DIR\""
if [ -e "$DATA_DIR/ai-lab" ] && [ ! -w "$DATA_DIR/ai-lab" ]; then
  die "$DATA_DIR/ai-lab is not writable by you. Fix: sudo chown -R \"\$(id -u):\$(id -g)\" \"$DATA_DIR\""
fi

# stop any previous copy of this agent, then make sure nothing else holds the port
launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
sleep 1
if [ -n "$(port_listeners)" ]; then
  echo "Port $PORT is already in use by:"; lsof -nP -iTCP:"$PORT" -sTCP:LISTEN || true
  die "stop that process first (a bridge started by hand or by another agent), then rerun."
fi

render > "$PLIST"
plutil -lint "$PLIST" >/dev/null || die "generated plist is invalid: $PLIST"
launchctl bootstrap "$DOMAIN" "$PLIST"

echo "Waiting for the bridge to listen on $PORT..."
for _ in $(seq 1 20); do
  PID="$(agent_pid || true)"
  if [ -n "${PID:-}" ] && port_listeners | grep -qx "$PID"; then
    echo "Running: $LABEL (pid $PID), http://127.0.0.1:$PORT"
    echo "It will start automatically at login. Logs: $DATA_DIR/bridge.log"
    exit 0
  fi
  sleep 1
done
echo "The agent is loaded but the bridge is not listening yet. State: $(agent_state)"
[ -f "$DATA_DIR/bridge.log" ] && { echo "--- last log lines"; tail -n 15 "$DATA_DIR/bridge.log"; }
exit 1
