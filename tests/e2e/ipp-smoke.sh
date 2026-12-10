#!/usr/bin/env bash
#
# End-to-end smoke test for the ps-printer-app FSDK OCI image.
#
# Starts the built image the way a user does (host network, a state volume)
# and talks to it only over its public interfaces from the host:
#   - the web interface answers with the application title;
#   - IPP Get-System-Attributes on /ipp/system succeeds;
#   - the generic PostScript driver is listed by the application;
#   - a printer added with that driver answers IPP Get-Printer-Attributes and
#     reports the generic PostScript make and model.
#
# The deeper print-path, payload and lifecycle checks live in
# tests/core-appliance.sh, tests/core-payload.sh and tests/print-routes.sh.
#
# Environment:
#   IMAGE  image to verify (default ghcr.io/projectbluefin/ps-printer-app:build,
#          the tag `just build` produces)
#   PORT   printer application port (default 18120)
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tests_dir="$(cd "$script_dir/.." && pwd)"
image="${IMAGE:-ghcr.io/projectbluefin/ps-printer-app:build}"
name="ps-printer-app-e2e-smoke"
port="${PORT:-18120}"
printer="e2e-smoke"
system_uri="ipp://127.0.0.1:${port}/ipp/system"
printer_uri="ipp://127.0.0.1:${port}/ipp/print/${printer}"

state_dir="$(mktemp -d)"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

cleanup() {
  podman rm -f "$name" >/dev/null 2>&1 || true
  podman unshare rm -rf "$state_dir" >/dev/null 2>&1 || true
  rm -rf "$state_dir"
}
trap cleanup EXIT

# First value of one attribute from an ipp-request.py response.
ipp_value() {
  local wanted="$1" line
  while IFS= read -r line; do
    if [[ "$line" == "$wanted="* ]]; then
      line="${line#*=}"
      printf '%s' "${line%%,*}"
      return 0
    fi
  done
  return 1
}

for tool in podman curl python3; do
  command -v "$tool" >/dev/null 2>&1 || fail "required tool not found: $tool"
done
podman image inspect "$image" >/dev/null 2>&1 || fail "image $image not found; run just build first"

echo "== Start the appliance =="
chmod 0777 "$state_dir"
podman run -d \
  --name "$name" \
  --network host \
  -e PORT="$port" \
  -v "$state_dir:/var/lib/ps-printer-app:Z" \
  "$image" >/dev/null

ready=0
for _ in $(seq 1 60); do
  if response="$(curl --fail --silent --show-error "http://127.0.0.1:${port}/" 2>/dev/null)" &&
    [[ "$response" == *'<title>PostScript Printer Application</title>'* ]]; then
    ready=1
    break
  fi
  sleep 1
done
if [[ "$ready" -ne 1 ]]; then
  podman logs "$name" >&2 || true
  fail "the web interface did not answer on port $port"
fi
echo "  ok: web interface answers on port $port"

echo "== IPP system service =="
# A request that takes about 30 s means the server paused its listener after an
# accepted connection (PAPPL 1.4.13 listener-pause bug); bound it so it cannot
# return unnoticed.
request_limit=10
started=$SECONDS
attributes="$(python3 "$tests_dir/ipp-request.py" "$system_uri" get-system-attributes)" ||
  fail "Get-System-Attributes on $system_uri failed"
elapsed=$((SECONDS - started))
((elapsed <= request_limit)) ||
  fail "Get-System-Attributes took ${elapsed}s, limit is ${request_limit}s (listener stall)"
status="$(ipp_value status <<<"$attributes")"
[[ "$status" == 0x0000 ]] || { printf '%s\n' "$attributes" >&2; fail "Get-System-Attributes returned $status"; }
system_name="$(ipp_value system-name <<<"$attributes")" || system_name=""
[[ -n "$system_name" ]] || fail "Get-System-Attributes returned no system-name"
echo "  ok: IPP system service answers as '$system_name'"

echo "== Driver listing =="
drivers="$(podman exec "$name" /usr/bin/ps-printer-app drivers)" || fail "the application could not list its drivers"
if [[ "$drivers" != *'"Generic Printer"'* ]]; then
  printf '%s\n' "$drivers" >&2
  fail "the application does not list the generic PostScript driver"
fi
echo "  ok: the generic PostScript driver is listed"

echo "== IPP printer =="
podman exec "$name" /usr/bin/ps-printer-app \
  -u "$system_uri" \
  -d "$printer" \
  -m generic \
  -v "cups:socket://127.0.0.1:9" add ||
  fail "could not add printer $printer with the generic driver"
started=$SECONDS
attributes="$(python3 "$tests_dir/ipp-request.py" "$printer_uri" get-printer-attributes)" ||
  fail "Get-Printer-Attributes on $printer_uri failed"
elapsed=$((SECONDS - started))
((elapsed <= request_limit)) ||
  fail "Get-Printer-Attributes took ${elapsed}s, limit is ${request_limit}s (listener stall)"
status="$(ipp_value status <<<"$attributes")"
[[ "$status" == 0x0000 ]] || { printf '%s\n' "$attributes" >&2; fail "Get-Printer-Attributes returned $status"; }
model="$(ipp_value printer-make-and-model <<<"$attributes")" || model=""
[[ "$model" == "Generic PostScript Printer" ]] ||
  fail "printer-make-and-model is '$model', expected 'Generic PostScript Printer'"
echo "  ok: printer $printer answers over IPP as '$model'"

echo "PASS: $image serves IPP and lists the generic PostScript driver"
