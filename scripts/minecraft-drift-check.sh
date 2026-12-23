#!/usr/bin/env bash
# Check the Minecraft server's systemd units still match what Terraform's
# bootstrap template would write, and lint the rendered bootstrap with
# ShellCheck. Use it after editing templates/user-data.sh.tftpl or the
# variables it uses, and after any hand change on the server.
#
# The bootstrap only runs on a new instance's first boot, so a template change
# does nothing to a running server: this shows what a rebuild would change.
#
# Usage: minecraft-drift-check.sh
# Needs: TF_TOKEN_app_terraform_io (HCP Terraform) and the lv426 AWS profile.
# Output files go to ./tmp/drift-check/. Exit status: 0 if no drift.
set -euo pipefail

log_info() { echo "ℹ $*"; }
log_success() { echo "✓ $*"; }
log_error() { echo "✗ $*" >&2; }
die() { log_error "$*"; exit 1; }

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
  exit 0
fi

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
STACK=$ROOT/terraform/dashwood-minecraft
OUT=$ROOT/tmp/drift-check
UNITS=(minecraft.service minecraft.socket minecraft-backup.service minecraft-backup.timer)
[[ -n "${TF_TOKEN_app_terraform_io:-}" ]] || die "set TF_TOKEN_app_terraform_io (HCP Terraform token)"
rm -rf "$OUT" && mkdir -p "$OUT/rendered" "$OUT/live"

log_info "rendering the bootstrap with the stack's current variables"
vars='mc_version = var.mc_version, java_xmx = var.java_xmx, java_major = local.java_versions[var.mc_version], backup_interval = var.backup_interval'
expr="jsonencode({ script = templatefile(\"templates/user-data.sh.tftpl\", { bucket = data.aws_s3_bucket.backup.id, prefix = local.prefix, $vars }), $vars })"
# terraform console reads one line at a time, so the expression is one line.
rendered=$(cd "$STACK" && terraform console <<<"$expr")
python3 -I - "$rendered" "$OUT" <<'EOF'
import json, sys
data = json.loads(json.loads(sys.argv[1]))  # console prints the JSON as an HCL string
out = sys.argv[2]
open(f"{out}/user-data.sh", "w").write(data["script"])
with open(f"{out}/vars.txt", "w") as f:
    f.write(" ".join(str(data[k]) for k in ("mc_version", "java_xmx", "java_major", "backup_interval")) + "\n")
EOF

if command -v shellcheck >/dev/null; then
  shellcheck "$OUT/user-data.sh" && log_success "rendered bootstrap passes shellcheck"
fi

log_info "reading the live units over SSM"
remote="uname -m; for u in ${UNITS[*]}; do echo \"@@@ \$u\"; cat \"/etc/systemd/system/\$u\"; done"
live=$("$HERE/ssm-run.sh" "$remote")
arch=$(head -1 <<<"$live")
python3 -I - "$live" "$OUT/live" <<'EOF'
import sys
text, out = sys.argv[1], sys.argv[2]
for block in text.split("@@@ ")[1:]:
    name, _, body = block.partition("\n")
    open(f"{out}/{name.strip()}", "w").write(body.rstrip("\n") + "\n")
EOF

# Expand the unit heredocs exactly as the bootstrap would on this server.
read -r mc_version java_xmx java_major backup_interval <"$OUT/vars.txt"
python3 -I - "$OUT/user-data.sh" "$OUT/rendered" "$arch" "$mc_version" "$java_xmx" "$java_major" "$backup_interval" <<'EOF'
import re, subprocess, sys
src, out, arch, ver, xmx, major, interval = sys.argv[1:8]
env = {
    "MC_DIR": "/opt/minecraft/server", "MC_VERSION": ver, "JAVA_XMX": xmx,
    "JAR": f"minecraft_server.{ver}.jar", "BACKUP_INTERVAL": interval,
    "JAVA": f"/usr/lib/jvm/java-{major}-amazon-corretto.{arch}/bin/java",
}
s = open(src).read()
for m in re.finditer(r"cat > /etc/systemd/system/([\w.-]+) <<(['\"]?)EOF\2\n(.*?)\nEOF\n", s, re.S):
    name, quote, body = m.groups()
    script = f"cat > '{out}/{name}' <<{quote}EOF{quote}\n{body}\nEOF\n"
    subprocess.run(["bash", "-c", script], check=True, env=env)
EOF

drift=0
for u in "${UNITS[@]}"; do
  [[ -f "$OUT/rendered/$u" ]] || { log_error "$u: not found in the rendered bootstrap"; drift=1; continue; }
  if diff -u <(grep -v '^#' "$OUT/rendered/$u") <(grep -v '^#' "$OUT/live/$u") >"$OUT/$u.diff"; then
    log_success "$u matches"
  else
    log_error "$u differs (- rendered by Terraform, + live on the server):"
    sed '1,2d' "$OUT/$u.diff"
    drift=1
  fi
done
exit "$drift"
