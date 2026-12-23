#!/usr/bin/env bash
# Download a copy of the Minecraft server from its S3 backup, to run locally
# or to hand to another server or host.
#
# Usage: minecraft-export.sh [--world-zip] [--dry-run] [DEST]
#   DEST         folder to download into (default ./tmp/minecraft-export)
#   --world-zip  also make DEST/world-<version>-<date>.zip: just the world plus
#                whitelist, ops and server.properties, for a host's
#                "world upload" or for single-player (unzip into saves/)
#   --dry-run    show what would be downloaded, change nothing
#
# Run the full copy locally with Java 25 (brew install --cask corretto@25):
#   cd DEST/server && java -Xmx3G -jar minecraft_server.<version>.jar nogui
# The copy is the last backup: it's taken every 15 minutes while the server
# runs, and when it stops. Don't play both copies: worlds can't be merged.
# Needs the lv426 profile (MFA).
set -euo pipefail

log_info() { echo "ℹ $*"; }
log_success() { echo "✓ $*"; }
log_warn() { echo "⚠ $*" >&2; }
log_error() { echo "✗ $*" >&2; }
die() { log_error "$*"; exit 1; }

export AWS_PROFILE=${AWS_PROFILE:-lv426} AWS_REGION=${AWS_REGION:-eu-west-2}
BUCKET=${BUCKET:-lv-426-minecraft-bucket}
PREFIX=${PREFIX:-servers/dashwood/}  # this server's folder in the bucket
SRC="s3://$BUCKET/$PREFIX"
DEST=./tmp/minecraft-export ZIP=false DRY_RUN=false
for arg in "$@"; do
  case "$arg" in
    --world-zip) ZIP=true ;;
    --dry-run) DRY_RUN=true ;;
    -h | --help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) die "unknown option $arg (see --help)" ;;
    *) DEST=$arg ;;
  esac
done

command -v aws >/dev/null || die "aws CLI not found"
[[ "$ZIP" == "true" ]] && { command -v zip >/dev/null || die "zip not found"; }
aws sts get-caller-identity >/dev/null 2>&1 || die "no AWS session for profile $AWS_PROFILE (log in with MFA first)"

jar=$(aws s3 ls "$SRC" | awk '{print $4}' | grep -E '^minecraft_server\..+\.jar$' | sort -V | tail -1)
[[ -n "$jar" ]] || die "no minecraft_server.<version>.jar in $SRC"
version=${jar#minecraft_server.}
version=${version%.jar}
saved=$(aws s3api head-object --bucket "$BUCKET" --key "${PREFIX}world/level.dat" --query LastModified --output text)
log_info "backup of $version, world last saved $saved"

state=$(aws ec2 describe-instances --filters Name=tag:Name,Values=lv426-minecraft Name=instance-state-name,Values=running \
  --query 'length(Reservations)' --output text 2>/dev/null || echo 0)
[[ "$state" == "0" ]] || log_warn "the server is running: this copy may be up to 15 minutes behind it"

excludes=(--exclude 'logs/*' --exclude 'crash-reports/*' --exclude '_pre-*')
if [[ "$DRY_RUN" == "true" ]]; then
  log_info "[DRY-RUN] Would download $SRC to $DEST/server"
  aws s3 sync "$SRC" "$DEST/server" "${excludes[@]}" --dryrun | wc -l | xargs printf 'ℹ [DRY-RUN] %s files to download\n'
  [[ "$ZIP" == "true" ]] && log_info "[DRY-RUN] Would make $DEST/world-$version-$(date +%Y%m%d).zip"
  exit 0
fi

mkdir -p "$DEST/server"
DEST=$(cd "$DEST" && pwd)
# sync is idempotent: a re-run fetches only what changed since the last export
aws s3 sync "$SRC" "$DEST/server" "${excludes[@]}" --only-show-errors
[[ -f "$DEST/server/$jar" && -f "$DEST/server/world/level.dat" ]] || die "download incomplete: $jar or world/level.dat missing"
files=$(find "$DEST/server" -type f | wc -l | tr -d ' ')
log_success "server copy in $DEST/server ($files files, $(du -sh "$DEST/server" | cut -f1))"

if [[ "$ZIP" == "true" ]]; then
  zipfile="$DEST/world-$version-$(date +%Y%m%d).zip"
  rm -f "$zipfile"
  (cd "$DEST/server" && zip -qr "$zipfile" world whitelist.json ops.json server.properties)
  log_success "world zip: $zipfile ($(du -h "$zipfile" | cut -f1)); needs Minecraft $version or newer"
fi
log_info "run it: cd $DEST/server && java -Xmx3G -jar $jar nogui  (Java 25)"
