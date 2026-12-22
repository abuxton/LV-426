#!/usr/bin/env bash
# Show who can get into the Minecraft server and who tried: version, whitelist,
# ops, bans, access-related settings, and recent joins and refusals from the logs.
# Read-only. Use it to check nobody has changed access.
#
# Usage: minecraft-audit.sh [--days N]   (default: logs from the last 30 days)
# Run from your Mac (lv426 profile): the script sends itself to the server over
# SSM (scripts/ssm-run.sh) and runs there with --remote.
set -euo pipefail

DAYS=30
REMOTE=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --days) DAYS=$2; shift ;;
    --remote) REMOTE=true ;;
    -h | --help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "✗ unknown argument $1" >&2; exit 1 ;;
  esac
  shift
done
[[ "$DAYS" =~ ^[0-9]+$ ]] || { echo "✗ --days must be a number" >&2; exit 1; }

if [[ "$REMOTE" != "true" ]]; then
  exec "$(dirname "$0")/ssm-run.sh" --file "$0" --remote --days "$DAYS"
fi

# --- on the server ---------------------------------------------------------------
cd /opt/minecraft/server

section() { printf '\n== %s\n' "$*"; }

section "server"
systemctl show minecraft.service -p ExecStart --value | grep -oE 'minecraft_server\.[^ ]+\.jar' | head -1
echo "service: $(systemctl is-active minecraft.service)   backup timer: $(systemctl is-active minecraft-backup.timer)"

section "access settings (server.properties)"
grep -E '^(white-list|enforce-whitelist|online-mode|enable-rcon|enable-query|server-ip|server-port|max-players|op-permission-level|gamemode|difficulty|pvp)=' server.properties | sort

python3 -I - <<'EOF'
import json, os
def load(name):
    try:
        with open(name) as f:
            return json.load(f)
    except FileNotFoundError:
        return None
print("\n== whitelist (whitelist.json)")
for e in sorted(load("whitelist.json") or [], key=lambda e: e["name"].lower()):
    print(f'  {e["name"]:<20} {e["uuid"]}')
print("\n== ops (ops.json)")
for e in load("ops.json") or []:
    print(f'  {e["name"]:<20} level {e["level"]}')
for name in ("banned-players.json", "banned-ips.json"):
    entries = load(name)
    label = "missing" if entries is None else f"{len(entries)} entries"
    print(f"\n== {name}: {label}")
    for e in entries or []:
        print(f'  {e.get("name") or e.get("ip")}: {e.get("reason", "")}')
mtimes = {n: os.path.getmtime(n) for n in ("whitelist.json", "ops.json", "server.properties") if os.path.exists(n)}
import time
print("\n== last modified")
for n, t in mtimes.items():
    print(f"  {n:<20} {time.strftime('%Y-%m-%d %H:%M UTC', time.gmtime(t))}")
EOF

section "joins, refusals and admin actions (last $DAYS days)"
find logs -maxdepth 1 \( -name '*.log.gz' -o -name '*.log' \) -mtime "-$DAYS" -print | sort |
  while read -r f; do
    case "$f" in *.gz) zcat "$f" ;; *) cat "$f" ;; esac |
      grep -E 'joined the game|lost connection: (You are|Outdated|Incompatible)|Made .* a server operator|no longer a server operator|to the whitelist|from the whitelist|Banned|Unbanned' |
      sed -E -e 's/com\.mojang\.authlib\.GameProfile@[^[]*\[id=[^,]*,name=([^,]*),.*\] \(\/?([^)]*)\)/\1 (\2)/' \
        -e "s|^|$(basename "${f%.gz}" .log) |"
  done | tail -40 || true
