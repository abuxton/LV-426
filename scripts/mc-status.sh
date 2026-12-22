#!/usr/bin/env bash
# Ask a Minecraft Java Edition server for its status (Server List Ping):
# version name, protocol number and players online. No game client needed.
#
# Usage: mc-status.sh [host] [port]
#   host  default mc.abcdevelopment.co.uk
#   port  default 25565
# Exit status: 0 if the server answered, 1 otherwise.
set -euo pipefail

log_success() { echo "✓ $*"; }
log_error() { echo "✗ $*" >&2; }

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
  exit 0
fi

HOST=${1:-mc.abcdevelopment.co.uk}
PORT=${2:-25565}

if ! out=$(python3 -I - "$HOST" "$PORT" <<'EOF'
import json, socket, struct, sys

host, port = sys.argv[1], int(sys.argv[2])

def varint(n):
    out = b""
    while True:
        b = n & 0x7F
        n >>= 7
        out += bytes([b | (0x80 if n else 0)])
        if not n:
            return out

def read_varint(sock):
    n = shift = 0
    while True:
        chunk = sock.recv(1)
        if not chunk:
            raise ConnectionError("connection closed")
        b = chunk[0]
        n |= (b & 0x7F) << shift
        shift += 7
        if not b & 0x80:
            return n

try:
    s = socket.create_connection((host, port), timeout=10)
except OSError as e:
    sys.exit(f"cannot connect: {e}")
with s:
    h = host.encode()
    # Handshake (protocol -1 = "just asking"), then status request.
    hs = varint(0) + varint(0xFFFFFFFF) + varint(len(h)) + h + struct.pack(">H", port) + varint(1)
    s.sendall(varint(len(hs)) + hs + varint(1) + varint(0))
    read_varint(s)  # packet length
    read_varint(s)  # packet id
    length = read_varint(s)
    data = b""
    while len(data) < length:
        part = s.recv(length - len(data))
        if not part:
            raise ConnectionError("short read")
        data += part
st = json.loads(data)
print(f'{st["version"]["name"]} (protocol {st["version"]["protocol"]}), '
      f'{st["players"]["online"]}/{st["players"]["max"]} players online')
EOF
); then
  log_error "no status answer from $HOST:$PORT"
  exit 1
fi
log_success "$HOST:$PORT: $out"
