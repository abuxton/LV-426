#!/usr/bin/env bash
# Compare the live Minecraft server directory with its folder in the backup
# bucket (PREFIX, default servers/dashwood/).
#
# The server's backup only adds and updates objects; it never deletes, because
# the instance role has no s3:DeleteObject. So files the game removes or moves
# (e.g. after a version upgrade) stay in the bucket and would come back on the
# next rebuild. This script lists both sides and reports:
#   missing  - on the server, not yet in the bucket (the next backup uploads them)
#   stale    - in the bucket, no longer on the server
# Safety copies under PREFIX/_pre-* and other servers' folders are never
# compared or touched.
#
# Usage: minecraft-backup-check.sh [--delete-stale [--yes]] [--dry-run]
#   --delete-stale  delete the stale objects (asks to confirm unless --yes)
#   --dry-run       with --delete-stale: list what would be deleted, delete nothing
# Run with the lv426 admin profile (MFA). Lists are kept in ./tmp/backup-check/.
# Exit status: 0 if the bucket matches the server, 1 if not (or on error).
set -euo pipefail
export LC_ALL=C # one sort order on both sides, or comm mis-pairs names

log_info() { echo "ℹ $*"; }
log_success() { echo "✓ $*"; }
log_warn() { echo "⚠ $*" >&2; }
log_error() { echo "✗ $*" >&2; }
die() { log_error "$*"; exit 1; }

BUCKET=${BUCKET:-lv-426-minecraft-bucket}
PREFIX=${PREFIX:-servers/dashwood/}  # this server's folder in the bucket
[[ "$PREFIX" =~ ^servers/[a-z0-9-]+/$ ]] || die "PREFIX must look like servers/<name>/ (got '$PREFIX')"
SERVER_DIR=/opt/minecraft/server
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$(cd "$HERE/.." && pwd)/tmp/backup-check
DELETE=false YES=false DRY_RUN=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --delete-stale) DELETE=true ;;
    --yes) YES=true ;;
    --dry-run) DRY_RUN=true ;;
    -h | --help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown argument $1 (see --help)" ;;
  esac
  shift
done

export AWS_PROFILE=${AWS_PROFILE:-lv426} AWS_REGION=${AWS_REGION:-eu-west-2}
mkdir -p "$OUT"

log_info "listing $SERVER_DIR on the server"
# Compressed, because SSM keeps only 24,000 characters of output.
"$HERE/ssm-run.sh" "cd $SERVER_DIR && find . -type f -printf '%P\n' | gzip -9 | base64 -w0" |
  base64 -d | gunzip | sort >"$OUT/server.txt"

log_info "listing s3://$BUCKET/$PREFIX (outside _pre-*)"
aws s3api list-objects-v2 --bucket "$BUCKET" --prefix "$PREFIX" --query 'Contents[].Key' --output text |
  tr '\t' '\n' | grep -v -e '^None$' -e '^$' | sed "s|^$PREFIX||" | grep -v '^_pre-' | sort >"$OUT/bucket.txt"

comm -23 "$OUT/server.txt" "$OUT/bucket.txt" >"$OUT/missing.txt"
comm -13 "$OUT/server.txt" "$OUT/bucket.txt" >"$OUT/stale.txt"
n_server=$(wc -l <"$OUT/server.txt" | tr -d ' ')
n_bucket=$(wc -l <"$OUT/bucket.txt" | tr -d ' ')
n_missing=$(wc -l <"$OUT/missing.txt" | tr -d ' ')
n_stale=$(wc -l <"$OUT/stale.txt" | tr -d ' ')

((n_server > 0)) || die "got an empty file list from the server; refusing to compare"
echo "server files: $n_server   bucket objects: $n_bucket   missing: $n_missing   stale: $n_stale"
if ((n_missing > 0)); then
  log_warn "$n_missing file(s) not backed up yet (normal for files newer than the last backup); see $OUT/missing.txt"
  head -5 "$OUT/missing.txt" | sed 's/^/  /'
fi
if ((n_stale > 0)); then
  log_warn "$n_stale stale object(s) in the bucket, by folder:"
  awk -F/ '{print ($2 == "" ? $1 : $1 "/" $2)}' "$OUT/stale.txt" | sort | uniq -c | sort -rn | head -15
fi

if [[ "$DELETE" == "true" && "$n_stale" -gt 0 ]]; then
  if [[ "$DRY_RUN" == "true" ]]; then
    log_info "[DRY-RUN] Would delete the $n_stale keys in $OUT/stale.txt"
  else
    if [[ "$YES" != "true" ]]; then
      read -r -p "Delete these $n_stale objects from s3://$BUCKET? Type yes: " answer
      [[ "$answer" == "yes" ]] || die "not confirmed; nothing deleted"
    fi
    split -l 1000 "$OUT/stale.txt" "$OUT/batch-"
    errors=0
    for batch in "$OUT"/batch-*; do
      python3 -I -c 'import json,sys; print(json.dumps({"Objects": [{"Key": sys.argv[2] + l.rstrip("\n")} for l in open(sys.argv[1]) if l.strip()], "Quiet": True}))' "$batch" "$PREFIX" >"$batch.json"
      result=$(aws s3api delete-objects --bucket "$BUCKET" --delete "file://$batch.json" --output json)
      errors=$((errors + $(python3 -I -c 'import json,sys; print(len(json.loads(sys.argv[1] or "{}").get("Errors", [])))' "$result")))
      rm -f "$batch" "$batch.json"
    done
    ((errors == 0)) || die "$errors object(s) could not be deleted"
    log_success "deleted $n_stale stale object(s)"
    n_stale=0
  fi
fi

if ((n_missing == 0 && n_stale == 0)); then
  log_success "the bucket matches the server"
else
  exit 1
fi
