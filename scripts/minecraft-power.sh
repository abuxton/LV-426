#!/usr/bin/env bash
# Turn the Minecraft server off when nobody needs it, and back on when they do.
#
# Usage: minecraft-power.sh status|on|off [--force] [--dry-run]
#   status  instance state, game version and players online
#   on      start the instance and wait until players can join (about 2 minutes)
#   off     refuse if anyone is online (unless --force), stop Minecraft cleanly
#           (it saves the world and backs up to S3), check the backup matches,
#           then stop the instance
#
# While off you pay only for the 20 GB disk (~$1.90/month) and the Elastic IP
# (~$3.60/month); the address mc.abcdevelopment.co.uk stays the same.
# Needs the lv426 profile (MFA) and TF_TOKEN_app_terraform_io, or INSTANCE set.
set -euo pipefail

log_info() { echo "ℹ $*"; }
log_success() { echo "✓ $*"; }
log_warn() { echo "⚠ $*" >&2; }
log_error() { echo "✗ $*" >&2; }
die() { log_error "$*"; exit 1; }

HERE=$(cd "$(dirname "$0")" && pwd)
export AWS_PROFILE=${AWS_PROFILE:-lv426} AWS_REGION=${AWS_REGION:-eu-west-2}
HOST=${MC_HOST:-mc.abcdevelopment.co.uk}
ACTION=${1:-}
shift || true
FORCE=false DRY_RUN=false
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=true ;;
    --dry-run) DRY_RUN=true ;;
    *) die "unknown argument $arg (see --help)" ;;
  esac
done

case "$ACTION" in
  status | on | off) ;;
  -h | --help | "") sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; [[ -n "$ACTION" ]] && exit 0 || exit 2 ;;
  *) die "unknown action $ACTION (see --help)" ;;
esac

if [[ -z "${INSTANCE:-}" ]]; then
  INSTANCE=$(terraform -chdir="$HERE/../terraform/dashwood-minecraft" output -raw instance_id 2>/dev/null) ||
    die "set INSTANCE or TF_TOKEN_app_terraform_io"
fi
export INSTANCE

state() { aws ec2 describe-instances --instance-ids "$INSTANCE" --query 'Reservations[0].Instances[0].State.Name' --output text; }

players_online() { # prints the number online, or "?" if the server doesn't answer
  local out
  out=$("$HERE/mc-status.sh" "$HOST" 2>/dev/null) || { echo "?"; return; }
  sed -nE 's/.*, ([0-9]+)\/[0-9]+ players online.*/\1/p' <<<"$out"
}

run() {
  if [[ "$DRY_RUN" == "true" ]]; then log_info "[DRY-RUN] Would execute: $*"; else "$@"; fi
}

case "$ACTION" in
  status)
    echo "instance $INSTANCE: $(state)"
    "$HERE/mc-status.sh" "$HOST" || true
    ;;

  on)
    s=$(state)
    if [[ "$s" == "running" ]]; then
      log_info "already running"
    else
      [[ "$s" == "stopped" ]] || die "instance is $s; wait until it is stopped or running"
      run aws ec2 start-instances --instance-ids "$INSTANCE" --output text >/dev/null
      [[ "$DRY_RUN" == "true" ]] && exit 0
      log_info "starting $INSTANCE"
      aws ec2 wait instance-running --instance-ids "$INSTANCE"
    fi
    [[ "$DRY_RUN" == "true" ]] && exit 0
    for _ in $(seq 1 40); do
      if "$HERE/mc-status.sh" "$HOST" >/dev/null 2>&1; then
        "$HERE/mc-status.sh" "$HOST"
        log_success "server is up: join $HOST"
        exit 0
      fi
      sleep 6
    done
    die "instance is running but Minecraft did not answer within 4 minutes; check: scripts/ssm-run.sh 'journalctl -u minecraft -n 50'"
    ;;

  off)
    s=$(state)
    [[ "$s" == "stopped" ]] && { log_info "already stopped"; exit 0; }
    [[ "$s" == "running" ]] || die "instance is $s"
    n=$(players_online)
    if [[ "$n" != "0" && "$FORCE" != "true" ]]; then
      die "players online: $n. Ask them to log off, or use --force"
    fi
    log_info "stopping Minecraft (saves the world and backs up to S3)"
    # Single quotes on purpose: this runs on the server.
    # shellcheck disable=SC2016
    run "$HERE/ssm-run.sh" 'minecraft-cmd "say Server shutting down now" || true; sleep 3; systemctl stop minecraft-backup.timer minecraft.service minecraft.socket; echo "minecraft stop result: $(systemctl show minecraft -p Result --value)"; journalctl -t minecraft-backup --since "-10 min" --no-pager | grep -o "backup to s3.*" | tail -1'
    if [[ "$DRY_RUN" != "true" ]]; then
      "$HERE/minecraft-backup-check.sh" || die "the backup does not match the server; instance left running (Minecraft is stopped)"
    fi
    run aws ec2 stop-instances --instance-ids "$INSTANCE" --output text >/dev/null
    [[ "$DRY_RUN" == "true" ]] && exit 0
    aws ec2 wait instance-stopped --instance-ids "$INSTANCE"
    log_success "instance stopped; turn it back on with: scripts/minecraft-power.sh on"
    ;;
esac
