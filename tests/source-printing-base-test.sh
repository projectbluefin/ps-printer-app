#!/usr/bin/env bash
# Host-only test for tests/source-printing-base.sh: the download of the shared
# startup library must survive temporary HTTP 503 answers, because a single one
# otherwise fails the whole image publish. Uses the real curl against a local
# server, so it needs no external network.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
server_pid=""
cleanup() {
  [[ -z "$server_pid" ]] || kill "$server_pid" 2>/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT

# Answers 503 twice, then serves a stand-in library.
cat > "$tmp/server.py" <<'PY'
import http.server
import os
import sys

tmp = sys.argv[1]
requests = 0


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        global requests
        requests += 1
        status, body = (503, b"") if requests <= 2 else (200, b"library_loaded=yes\n")
        with open(os.path.join(tmp, "requests"), "w") as count:
            count.write(str(requests))
        self.send_response(status)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
with open(os.path.join(tmp, "port.new"), "w") as port:
    port.write(str(server.server_port))
os.rename(os.path.join(tmp, "port.new"), os.path.join(tmp, "port"))
server.serve_forever()
PY
python3 "$tmp/server.py" "$tmp" &
server_pid=$!
for _ in {1..50}; do
  [[ -s "$tmp/port" ]] && break
  sleep 0.1
done
[[ -s "$tmp/port" ]] || { echo "the local test server did not start" >&2; exit 1; }

# Send the helper's GitHub request to the local server; keep every other option.
mkdir "$tmp/bin"
cat > "$tmp/bin/curl" <<'SH'
#!/usr/bin/env bash
args=()
for arg in "$@"; do
  args+=("${arg/#https:\/\/raw.githubusercontent.com/$TEST_SERVER}")
done
exec "$REAL_CURL" --noproxy '*' "${args[@]}"
SH
chmod +x "$tmp/bin/curl"

if ! output="$(env -u PRINTER_APP_ENTRYPOINT_COMMON \
  REAL_CURL="$(command -v curl)" TEST_SERVER="http://127.0.0.1:$(cat "$tmp/port")" \
  PATH="$tmp/bin:$PATH" \
  bash -c 'source "$1"; printf "%s\n" "${library_loaded:-no}"' _ \
  "$root/tests/source-printing-base.sh" 2>"$tmp/err")"; then
  echo "the library download did not survive two temporary 503 answers:" >&2
  cat "$tmp/err" >&2
  exit 1
fi
[[ "$output" == yes ]] || { echo "the downloaded library was not sourced: $output" >&2; exit 1; }
[[ "$(cat "$tmp/requests")" == 3 ]] || { echo "expected 3 requests, got $(cat "$tmp/requests")" >&2; exit 1; }

echo "source-printing-base: the shared library download survives temporary server errors"
