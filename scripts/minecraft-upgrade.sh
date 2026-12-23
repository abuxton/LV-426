#!/usr/bin/env bash
# Upgrade the Minecraft server's world to a newer game version, safely.
#
# Runs ON the server instance as root (deliver it over SSM). Every step is
# idempotent: re-running a finished step skips it. The live server directory
# is never modified until `cutover`.
#
# Usage: minecraft-upgrade.sh [--dry-run] <command> [args]
#
#   snapshot             Copy the stopped live server to s3://$BUCKET/_pre-upgrade/ and verify it
#   prepare-java         Install Corretto 17, 21 and 25 alongside 11; keep 11 as the default java
#   fetch <ver>          Download a server jar from Mojang and verify its SHA-1 against the manifest
#   verify-jar <file> <ver>
#                        Check a jar's SHA-1 against Mojang's manifest (used by fetch)
#   rehearsal-copy       Copy the live directory to the rehearsal directory, local-only port
#   step <ver>           Convert the rehearsal world to <ver> with --forceUpgrade, check its log
#   rehearsal-start      Run the rehearsal on the target version for the owner to inspect
#   rehearsal-stop       Stop the rehearsal server
#   rollback-test        Restore _pre-upgrade/ to a scratch directory and start 1.16.5 on it
#   cutover              Make the rehearsal the live server on the target version
#   status               Show what has been done so far
#
# Environment: BUCKET (default lv-426-minecraft-bucket), PREFIX (the server's
#              folder, default servers/dashwood/), TARGET (default 26.4.1),
#              STEP_TIMEOUT seconds per step (default 10800).
set -euo pipefail

BUCKET=${BUCKET:-lv-426-minecraft-bucket}
PREFIX=${PREFIX:-servers/dashwood/}  # this server's folder in the bucket
TARGET=${TARGET:-26.4.1}
FROM_VERSION=1.16.5
STEPS=(1.17.1 1.18.2 1.20.4 1.21.11 26.4.1)
STEP_TIMEOUT=${STEP_TIMEOUT:-10800}
HEAP=${HEAP:-3G}

MC_HOME=/opt/minecraft
LIVE=$MC_HOME/server
REHEARSAL=$MC_HOME/rehearsal
JARS=$MC_HOME/rehearsal-jars
ROLLBACK=$MC_HOME/rollback-test
LOGS=$MC_HOME/upgrade-logs
OLD_LIVE=$MC_HOME/server-$FROM_VERSION
REHEARSAL_PORT=25566
ROLLBACK_PORT=25567
MANIFEST_URL=https://piston-meta.mojang.com/mc/game/version_manifest_v2.json
DRY_RUN=false

log_info() { echo "ℹ $*"; logger -t minecraft-upgrade "INFO $*" || true; }
log_success() { echo "✓ $*"; logger -t minecraft-upgrade "OK $*" || true; }
log_warn() { echo "⚠ $*" >&2; logger -t minecraft-upgrade "WARN $*" || true; }
log_error() { echo "✗ $*" >&2; logger -t minecraft-upgrade "ERROR $*" || true; }
die() { log_error "$*"; exit 1; }
trap 'log_error "failed at line $LINENO (exit $?)"' ERR

# run CMD...: execute, or only describe it under --dry-run.
run() {
  if [[ "$DRY_RUN" == "true" ]]; then
    log_info "[DRY-RUN] Would execute: $*"
  else
    "$@"
  fi
}

# Java major version each server version needs. Unknown versions are refused.
java_major() {
  case "$1" in
    1.16.5) echo 11 ;;
    1.17.1 | 1.18.2 | 1.20.4) echo 17 ;;
    1.21.11) echo 21 ;;
    26.*) echo 25 ;;
    *) die "no Java mapping for version $1" ;;
  esac
}

java_bin() {
  echo "/usr/lib/jvm/java-$(java_major "$1")-amazon-corretto.$(uname -m)/bin/java"
}

jar_name() { echo "minecraft_server.$1.jar"; }

require_root() { [[ $EUID -eq 0 ]] || die "run as root"; }

require_stopped() {
  if systemctl is-active --quiet minecraft.service; then
    die "the live server is running; stop it first (systemctl stop minecraft.service)"
  fi
}

rehearsal_running() { systemctl is-active --quiet minecraft-rehearsal.service; }

# local_stats DIR: "<file count> <total bytes>"
local_stats() {
  find "$1" -type f -printf '%s\n' | awk '{n++; s+=$1} END {printf "%d %d\n", n, s}'
}

# s3_stats PATH: "<object count> <total bytes>" for PATH inside $PREFIX
s3_stats() {
  # `aws s3 ls` exits 1 for an empty prefix; that just means "0 0".
  { aws s3 ls "s3://$BUCKET/$PREFIX$1" --recursive --summarize || true; } |
    awk '/Total Objects:/ {n=$3} /Total Size:/ {s=$3} END {printf "%d %d\n", n, s}'
}

# set_prop FILE KEY VALUE
set_prop() {
  if grep -q "^$2=" "$1"; then
    run sed -i "s|^$2=.*|$2=$3|" "$1"
  else
    if [[ "$DRY_RUN" == "true" ]]; then
      log_info "[DRY-RUN] Would append $2=$3 to $1"
    else
      echo "$2=$3" >>"$1"
    fi
  fi
}

# --- server process control (rehearsal / rollback test) -----------------------
# A transient systemd unit runs the server as the minecraft user. Its stdin is
# a FIFO, so `stop` can be sent; the exit status is written to <dir>/.exitcode.

start_server() { # start_server UNIT DIR VERSION [extra server args...]
  local unit=$1 dir=$2 ver=$3
  shift 3
  local java jar fifo
  java=$(java_bin "$ver")
  jar=$JARS/$(jar_name "$ver")
  [[ -f "$jar" ]] || jar=$dir/$(jar_name "$ver")
  [[ -f "$jar" ]] || die "jar for $ver not found in $JARS or $dir"
  [[ -x "$java" ]] || die "Java for $ver not installed: $java (run prepare-java)"
  fifo=$dir/.stdin
  run rm -f "$fifo" "$dir/.exitcode"
  # A copied directory carries the previous run's latest.log (with its own
  # "Done ("); move it aside so wait_for_done only sees this run.
  if [[ -f "$dir/logs/latest.log" ]]; then
    run mv "$dir/logs/latest.log" "$dir/logs/previous-$(date -u +%Y%m%dT%H%M%S).log"
  fi
  run runuser -u minecraft -- mkfifo "$fifo"
  log_info "starting $ver in $dir as $unit ($java)"
  # The inner script is expanded by the child bash, not here.
  # shellcheck disable=SC2016
  run systemd-run --unit="$unit" --uid=minecraft --gid=minecraft \
    --property=WorkingDirectory="$dir" --property=MemoryMax=3600M \
    /bin/bash -c 'exec 3<>"$1"; shift; "$@" <&3; echo $? > .exitcode' _ \
    "$fifo" "$java" -Xms1G "-Xmx$HEAP" -jar "$jar" "$@" nogui
}

send_cmd() { # send_cmd DIR COMMAND
  run bash -c 'printf "%s\n" "$2" > "$1/.stdin"' _ "$1" "$2"
}

# wait_for_done DIR UNIT TIMEOUT: wait until the log shows "Done (" or the unit dies.
wait_for_done() {
  local dir=$1 unit=$2 timeout=$3 waited=0
  [[ "$DRY_RUN" == "true" ]] && { log_info "[DRY-RUN] Would wait for 'Done (' in $dir/logs/latest.log"; return 0; }
  sleep 5
  until grep -q 'Done (' "$dir/logs/latest.log" 2>/dev/null; do
    systemctl is-active --quiet "$unit" || die "$unit exited before finishing startup; see $dir/logs/latest.log"
    ((waited += 15))
    ((waited < timeout)) || die "timed out after ${timeout}s waiting for $unit"
    if ((waited % 300 == 0)); then
      log_info "still working (${waited}s): $(grep -oE '[0-9]+% completed' "$dir/logs/latest.log" 2>/dev/null | tail -1 || true)"
    fi
    sleep 15
  done
}

stop_server() { # stop_server DIR UNIT
  local dir=$1 unit=$2 waited=0
  systemctl is-active --quiet "$unit" || { log_info "$unit is not running"; return 0; }
  send_cmd "$dir" stop
  [[ "$DRY_RUN" == "true" ]] && return 0
  while systemctl is-active --quiet "$unit"; do
    ((waited += 2))
    ((waited < 300)) || die "$unit did not stop within 300s"
    sleep 2
  done
  local code
  code=$(cat "$dir/.exitcode" 2>/dev/null || echo missing)
  [[ "$code" == "0" ]] || die "$unit exited with status $code"
  log_success "$unit stopped cleanly"
}

# check_log FILE: fail on ERROR/FATAL lines; report data-related WARN lines.
check_log() {
  local file=$1 errors warns
  errors=$(grep -E '/(ERROR|FATAL)\]' "$file" || true)
  warns=$(grep -E '/WARN\]' "$file" | grep -iE 'chunk|level|player|region|corrupt|datafix|failed' || true)
  if [[ -n "$warns" ]]; then
    log_warn "data-related warnings in $(basename "$file"): $(printf '%s\n' "$warns" | wc -l)"
    printf '%s\n' "$warns" | head -20 >&2
  fi
  if [[ -n "$errors" ]]; then
    log_error "errors in $(basename "$file"):"
    printf '%s\n' "$errors" | head -40 >&2
    return 1
  fi
}

# --- commands -------------------------------------------------------------------

cmd_snapshot() {
  require_stopped
  local want have
  want=$(local_stats "$LIVE")
  have=$(s3_stats _pre-upgrade/)
  if [[ "$want" == "$have" ]]; then
    log_success "_pre-upgrade/ already matches the live directory ($want)"
    return 0
  fi
  log_info "copying $LIVE to s3://$BUCKET/${PREFIX}_pre-upgrade/ (live: $want files/bytes)"
  run aws s3 sync "$LIVE" "s3://$BUCKET/${PREFIX}_pre-upgrade/" --only-show-errors
  [[ "$DRY_RUN" == "true" ]] && return 0
  have=$(s3_stats _pre-upgrade/)
  [[ "$want" == "$have" ]] || die "_pre-upgrade/ does not match: live '$want' vs S3 '$have'"
  log_success "_pre-upgrade/ verified: $have (objects bytes)"
}

cmd_prepare_java() {
  local v pkg
  for v in 17 21 25; do
    pkg=java-$v-amazon-corretto-headless
    if rpm -q "$pkg" >/dev/null 2>&1; then
      log_info "$pkg already installed"
    else
      run dnf install -y -q "$pkg"
    fi
  done
  # Installing newer Corretto moves the `java` alternative; the live 1.16.5
  # unit runs /usr/bin/java, so pin it back to 11.
  run alternatives --set java "$(java_bin "$FROM_VERSION")"
  for v in 1.16.5 1.17.1 1.21.11 26.4.1; do
    [[ "$DRY_RUN" == "true" ]] && break
    "$(java_bin "$v")" -version 2>&1 | head -1 | sed "s|^|  $v -> |"
  done
  [[ "$DRY_RUN" == "true" ]] || log_success "default java: $(readlink -f /usr/bin/java)"
}

manifest_server() { # manifest_server VERSION -> "<url> <sha1>"
  python3 -I - "$MANIFEST_URL" "$1" <<'EOF'
import json, sys, urllib.request
manifest_url, version = sys.argv[1], sys.argv[2]
with urllib.request.urlopen(manifest_url, timeout=30) as r:
    versions = {v["id"]: v["url"] for v in json.load(r)["versions"]}
if version not in versions:
    sys.exit(f"version {version} not in Mojang manifest")
with urllib.request.urlopen(versions[version], timeout=30) as r:
    server = json.load(r)["downloads"]["server"]
print(server["url"], server["sha1"])
EOF
}

cmd_verify_jar() {
  local file=$1 ver=$2 url sha1 actual
  read -r url sha1 < <(manifest_server "$ver")
  [[ -n "$sha1" ]] || die "no SHA-1 for $ver in manifest"
  actual=$(sha1sum "$file" | awk '{print $1}')
  if [[ "$actual" != "$sha1" ]]; then
    log_error "SHA-1 mismatch for $file: got $actual, manifest says $sha1"
    return 1
  fi
  log_success "$(basename "$file") SHA-1 matches Mojang's manifest"
}

cmd_fetch() {
  local ver=${1:?usage: fetch <version>} url sha1 dest tmp
  java_major "$ver" >/dev/null
  dest=$JARS/$(jar_name "$ver")
  run install -d -o minecraft -g minecraft -m 0750 "$JARS"
  if [[ -f "$dest" ]] && cmd_verify_jar "$dest" "$ver" >/dev/null 2>&1; then
    log_info "$(basename "$dest") already present and verified"
  else
    read -r url sha1 < <(manifest_server "$ver")
    [[ -n "$url" && -n "$sha1" ]] || die "could not read $ver from Mojang's manifest"
    log_info "downloading $ver from $url"
    if [[ "$DRY_RUN" == "true" ]]; then
      log_info "[DRY-RUN] Would download and verify $dest"
      return 0
    fi
    tmp=$(mktemp "$JARS/.download.XXXXXX")
    curl -fsSL --retry 3 -o "$tmp" "$url"
    if ! cmd_verify_jar "$tmp" "$ver"; then
      rm -f "$tmp"
      die "refusing unverified jar for $ver"
    fi
    chown minecraft:minecraft "$tmp"
    mv "$tmp" "$dest"
  fi
  [[ "$DRY_RUN" == "true" ]] && return 0
  # Does this jar accept --forceUpgrade? Ask it, in a throwaway directory.
  local scratch help
  scratch=$(mktemp -d)
  chown minecraft:minecraft "$scratch"
  help=$(cd "$scratch" && timeout 120 runuser -u minecraft -- "$(java_bin "$ver")" -jar "$dest" --help 2>&1 || true)
  rm -rf "$scratch"
  if grep -q -- '--forceUpgrade' <<<"$help"; then
    log_success "$ver supports --forceUpgrade"
  else
    log_warn "$ver does not list --forceUpgrade; chunks will convert as they are loaded"
  fi
}

cmd_rehearsal_copy() {
  require_stopped
  if [[ -d "$REHEARSAL" ]]; then
    log_info "$REHEARSAL already exists; leaving it as is"
  else
    log_info "copying $LIVE to $REHEARSAL"
    run cp -a "$LIVE" "$REHEARSAL"
  fi
  set_prop "$REHEARSAL/server.properties" server-ip 127.0.0.1
  set_prop "$REHEARSAL/server.properties" server-port "$REHEARSAL_PORT"
  run install -d -o minecraft -g minecraft -m 0750 "$LOGS"
  log_success "rehearsal directory ready on 127.0.0.1:$REHEARSAL_PORT"
}

cmd_step() {
  local ver=${1:?usage: step <version>} marker prev="" s
  [[ -d "$REHEARSAL" ]] || die "no rehearsal directory; run rehearsal-copy"
  require_stopped
  rehearsal_running && die "the rehearsal server is running; run rehearsal-stop"
  for s in "${STEPS[@]}"; do
    [[ "$s" == "$ver" ]] && break
    prev=$s
  done
  [[ " ${STEPS[*]} " == *" $ver "* ]] || die "$ver is not one of the steps: ${STEPS[*]}"
  if [[ -n "$prev" && ! -f "$REHEARSAL/.upgrade-step-$prev.done" ]]; then
    die "step $prev has not completed yet"
  fi
  marker=$REHEARSAL/.upgrade-step-$ver.done
  if [[ -f "$marker" ]]; then
    log_info "step $ver already done: $(cat "$marker")"
    return 0
  fi
  local started=$SECONDS
  start_server minecraft-rehearsal "$REHEARSAL" "$ver" --forceUpgrade
  wait_for_done "$REHEARSAL" minecraft-rehearsal "$STEP_TIMEOUT"
  stop_server "$REHEARSAL" minecraft-rehearsal
  [[ "$DRY_RUN" == "true" ]] && return 0
  cp "$REHEARSAL/logs/latest.log" "$LOGS/step-$ver.log"
  grep -q "Starting minecraft server version $ver" "$LOGS/step-$ver.log" ||
    die "log does not report version $ver"
  check_log "$LOGS/step-$ver.log" || die "step $ver logged errors; stopping the sequence"
  local regions
  regions=$(find "$REHEARSAL/world" -name '*.mca' | wc -l)
  echo "$(date -u +%FT%TZ) seconds=$((SECONDS - started)) regions=$regions size=$(du -sh "$REHEARSAL/world" | cut -f1)" >"$marker"
  log_success "step $ver done: $(cat "$marker")"
  grep -E 'World optimi[sz]a?ti?on finished|Done \(' "$LOGS/step-$ver.log" | sed 's/^/  /' || true
}

cmd_rehearsal_start() {
  [[ -f "$REHEARSAL/.upgrade-step-$TARGET.done" ]] || die "the rehearsal has not reached $TARGET"
  require_stopped
  if rehearsal_running; then
    log_info "rehearsal already running"
  else
    start_server minecraft-rehearsal "$REHEARSAL" "$TARGET"
    wait_for_done "$REHEARSAL" minecraft-rehearsal 900
  fi
  [[ "$DRY_RUN" == "true" ]] && return 0
  ss -ltn | grep -E ":$REHEARSAL_PORT\b" | sed 's/^/  /'
  log_success "rehearsal on $TARGET listening on 127.0.0.1:$REHEARSAL_PORT"
}

cmd_rehearsal_stop() { stop_server "$REHEARSAL" minecraft-rehearsal; }

cmd_rollback_test() {
  require_stopped
  rehearsal_running && die "stop the rehearsal first"
  if [[ ! -d "$ROLLBACK" ]]; then
    run install -d -o minecraft -g minecraft -m 0750 "$ROLLBACK"
    log_info "restoring s3://$BUCKET/${PREFIX}_pre-upgrade/ into $ROLLBACK"
    run aws s3 sync "s3://$BUCKET/${PREFIX}_pre-upgrade/" "$ROLLBACK" --only-show-errors
    run chown -R minecraft:minecraft "$ROLLBACK"
  fi
  set_prop "$ROLLBACK/server.properties" server-ip 127.0.0.1
  set_prop "$ROLLBACK/server.properties" server-port "$ROLLBACK_PORT"
  start_server minecraft-rollback "$ROLLBACK" "$FROM_VERSION"
  wait_for_done "$ROLLBACK" minecraft-rollback 900
  stop_server "$ROLLBACK" minecraft-rollback
  [[ "$DRY_RUN" == "true" ]] && return 0
  cp "$ROLLBACK/logs/latest.log" "$LOGS/rollback-test.log"
  grep -q "Starting minecraft server version $FROM_VERSION" "$LOGS/rollback-test.log" || die "rollback did not start $FROM_VERSION"
  if grep -qE 'Forcing world upgrade|Upgrading level' "$LOGS/rollback-test.log"; then
    die "rollback test converted the world"
  fi
  check_log "$LOGS/rollback-test.log" || die "rollback test logged errors"
  run rm -rf "$ROLLBACK"
  log_success "rollback to $FROM_VERSION works from _pre-upgrade/"
}

cmd_cutover() {
  [[ -f "$REHEARSAL/.upgrade-step-$TARGET.done" ]] || die "the rehearsal has not reached $TARGET"
  require_stopped
  rehearsal_running && die "stop the rehearsal first (rehearsal-stop)"
  [[ -e "$OLD_LIVE" ]] && die "$OLD_LIVE already exists; cutover has already run?"
  local java jar
  java=$(java_bin "$TARGET")
  jar=$(jar_name "$TARGET")
  run cp -p "$JARS/$jar" "$REHEARSAL/$jar"
  set_prop "$REHEARSAL/server.properties" server-ip ""
  set_prop "$REHEARSAL/server.properties" server-port 25565
  run rm -f "$REHEARSAL/.stdin" "$REHEARSAL/.exitcode" "$REHEARSAL"/.upgrade-step-*.done
  run mv "$LIVE" "$OLD_LIVE"
  run mv "$REHEARSAL" "$LIVE"
  run sed -i -E "s|^ExecStart=.*|ExecStart=$java -Xms1G -Xmx$HEAP -jar $jar nogui|" /etc/systemd/system/minecraft.service
  run sed -i -E "s|^Description=Minecraft server .*|Description=Minecraft server $TARGET|" /etc/systemd/system/minecraft.service
  local since waited=0
  since=$(date '+%F %T')
  run systemctl daemon-reload
  run systemctl start minecraft.service
  [[ "$DRY_RUN" == "true" ]] && return 0
  # Process substitution, not a pipe: grep -q closing early would SIGPIPE
  # journalctl and, under pipefail, read as "not found".
  until grep -q 'Done (' < <(journalctl -u minecraft.service --since "$since" --no-pager); do
    ((waited += 5))
    ((waited < 900)) || die "live server did not finish starting on $TARGET"
    sleep 5
  done
  grep -E 'Starting minecraft server version|Done \(' < <(journalctl -u minecraft.service --since "$since" --no-pager) | sed 's/^/  /'
  log_success "live server now runs $TARGET; the old directory is $OLD_LIVE"
}

cmd_status() {
  echo "live:      $(systemctl is-active minecraft.service) ($(systemctl show minecraft.service -p ExecStart --value | grep -oE 'minecraft_server\.[^ ]+\.jar' | head -1))"
  echo "timer:     $(systemctl is-active minecraft-backup.timer)"
  echo "rehearsal: $(systemctl is-active minecraft-rehearsal.service 2>/dev/null || true)"
  local s
  for s in "${STEPS[@]}"; do
    printf '  step %-8s %s\n' "$s" "$(cat "$REHEARSAL/.upgrade-step-$s.done" 2>/dev/null || echo pending)"
  done
  echo "jars:      $(find "$JARS" -maxdepth 1 -name '*.jar' -printf '%f ' 2>/dev/null || true)"
  echo "_pre-upgrade/: $(s3_stats _pre-upgrade/) (objects bytes)"
}

main() {
  if [[ "${1:-}" == "--dry-run" ]]; then
    DRY_RUN=true
    shift
  fi
  local cmd=${1:-}
  shift || true
  if [[ -z "$cmd" || "$cmd" == "-h" || "$cmd" == "--help" || "$cmd" == "help" ]]; then
    sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'
    [[ -n "$cmd" ]] && exit 0 || exit 2
  fi
  require_root
  exec 9>/run/minecraft-upgrade.lock
  flock -n 9 || die "another minecraft-upgrade is running"
  case "$cmd" in
    snapshot) cmd_snapshot ;;
    prepare-java) cmd_prepare_java ;;
    fetch) cmd_fetch "$@" ;;
    verify-jar) cmd_verify_jar "$@" ;;
    rehearsal-copy) cmd_rehearsal_copy ;;
    step) cmd_step "$@" ;;
    rehearsal-start) cmd_rehearsal_start ;;
    rehearsal-stop) cmd_rehearsal_stop ;;
    rollback-test) cmd_rollback_test ;;
    cutover) cmd_cutover ;;
    status) cmd_status ;;
    *) sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
  esac
}

main "$@"
