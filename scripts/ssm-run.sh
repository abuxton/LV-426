#!/usr/bin/env bash
# Run a command on the Minecraft server through SSM Run Command and print its output.
#
# Usage:
#   ssm-run.sh [options] '<shell command>'
#   ssm-run.sh [options] --file <local-script> [args...]    run a local script there
#   ssm-run.sh [options] --install <local-file> <remote-path> [mode]
#                                                            copy a file there (default mode 0750)
# Options:
#   -i, --instance ID   target instance (default: $INSTANCE, else the terraform/dashwood-minecraft output)
#   -t, --timeout SECS  how long the command may run (default: $TIMEOUT, else 600)
#   -n, --dry-run       show what would be sent, send nothing
#   -h, --help
# Environment: AWS_PROFILE (default lv426), AWS_REGION (default eu-west-2).
#
# SSM keeps at most 24,000 characters of stdout. For big output, compress it on
# the server and decode here, e.g.:
#   ssm-run.sh 'find /opt -type f | gzip | base64 -w0' | base64 -d | gunzip
# That carries roughly 150-200 KB of text (about 18 KB once compressed).
# Exit status: 0 if the command succeeded on the server, 1 otherwise.
set -euo pipefail

log_info() { echo "ℹ $*" >&2; }
log_warn() { echo "⚠ $*" >&2; }
log_error() { echo "✗ $*" >&2; }
die() { log_error "$*"; exit 1; }
usage() { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; }

export AWS_PROFILE=${AWS_PROFILE:-lv426}
export AWS_REGION=${AWS_REGION:-eu-west-2}
REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
INSTANCE=${INSTANCE:-}
TIMEOUT=${TIMEOUT:-600}
DRY_RUN=false
MODE="command"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -i | --instance) INSTANCE=$2; shift 2 ;;
    -t | --timeout) TIMEOUT=$2; shift 2 ;;
    -n | --dry-run) DRY_RUN=true; shift ;;
    -h | --help) usage; exit 0 ;;
    --file) MODE="file"; shift; break ;;
    --install) MODE="install"; shift; break ;;
    --) shift; break ;;
    -*) die "unknown option $1 (see --help)" ;;
    *) break ;;
  esac
done
[[ $# -gt 0 ]] || { usage >&2; exit 2; }
[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "timeout must be whole seconds"

if [[ -z "$INSTANCE" ]]; then
  INSTANCE=$(terraform -chdir="$REPO_ROOT/terraform/dashwood-minecraft" output -raw instance_id 2>/dev/null) ||
    die "no instance: set INSTANCE or pass --instance (terraform output needs TF_TOKEN_app_terraform_io)"
fi

# Build the remote command. Files travel base64-encoded inside the command.
case "$MODE" in
  command)
    cmd=$1
    ;;
  file)
    file=$1
    shift
    [[ -f "$file" ]] || die "no such file: $file"
    b64=$(base64 <"$file" | tr -d '\n')
    args=$(printf ' %q' "$@")
    cmd="f=\$(mktemp) && echo '$b64' | base64 -d > \"\$f\" && bash \"\$f\"$args; rc=\$?; rm -f \"\$f\"; exit \$rc"
    ;;
  install)
    [[ $# -ge 2 ]] || die "usage: --install <local-file> <remote-path> [mode]"
    file=$1 dest=$2 mode=${3:-0750}
    [[ -f "$file" ]] || die "no such file: $file"
    b64=$(base64 <"$file" | tr -d '\n')
    cmd="echo '$b64' | base64 -d > '$dest.new' && chmod $mode '$dest.new' && mv '$dest.new' '$dest' && sha256sum '$dest'"
    log_info "local sha256: $(shasum -a 256 "$file" | awk '{print $1}')"
    ;;
esac

if ((${#cmd} > 60000)); then
  die "command is ${#cmd} bytes; SSM accepts about 64 KB. Put large files in place another way."
fi

if [[ "$DRY_RUN" == "true" ]]; then
  log_info "[DRY-RUN] Would run on $INSTANCE (timeout ${TIMEOUT}s, ${#cmd} bytes):"
  [[ "$MODE" == "command" ]] && printf '%s\n' "$cmd" >&2
  exit 0
fi

params=$(python3 -I -c 'import json,sys; print(json.dumps({"commands": [sys.argv[1]], "executionTimeout": [sys.argv[2]]}))' "$cmd" "$TIMEOUT")
id=$(aws ssm send-command --instance-ids "$INSTANCE" --document-name AWS-RunShellScript \
  --parameters "$params" --query Command.CommandId --output text)

status=Pending
for _ in $(seq 1 $((TIMEOUT / 5 + 12))); do
  status=$(aws ssm get-command-invocation --command-id "$id" --instance-id "$INSTANCE" \
    --query Status --output text 2>/dev/null || echo Pending)
  case "$status" in Success | Failed | TimedOut | Cancelled) break ;; esac
  sleep 5
done

out=$(aws ssm get-command-invocation --command-id "$id" --instance-id "$INSTANCE" --output json)
python3 -I -c '
import json, sys
d = json.loads(sys.argv[1])
sys.stdout.write(d.get("StandardOutputContent", ""))
err = d.get("StandardErrorContent", "")
if err:
    sys.stderr.write(err)
' "$out"
if (($(python3 -I -c 'import json,sys; print(len(json.loads(sys.argv[1]).get("StandardOutputContent","")))' "$out") >= 24000)); then
  log_warn "output reached SSM's 24,000-character limit and is probably cut off (see --help)"
fi
[[ "$status" == "Success" ]] || die "command $status on $INSTANCE (command id $id)"
