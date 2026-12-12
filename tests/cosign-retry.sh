#!/usr/bin/env bash
set -euo pipefail

# Host-only test for scripts/cosign-retry.sh: proves that release signing and
# verification survive transient Sigstore/Rekor HTTP 5xx errors and GHCR
# signature propagation delays while still failing closed on persistent errors
# or malformed CLI invocations.
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin"
export PATH="$tmp/bin:$PATH"
export COUNT="$tmp/count"
export LOG="$tmp/log"
export OUT_BODY="$tmp/out-body"
export ERR_BODY="$tmp/err-body"
export FAIL_ERR="$tmp/fail-err"

cat > "$tmp/bin/cosign" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'cosign %s\n' "$*" >> "$LOG"
count="$(cat "$COUNT" 2>/dev/null || echo 0)"
count=$((count + 1))
echo "$count" > "$COUNT"

if [[ "$count" -le "${FAIL_TIMES:-0}" ]]; then
  cat "$FAIL_ERR" >&2
  exit "${FAIL_RC:-1}"
fi
if [[ -f "$ERR_BODY" ]]; then
  cat "$ERR_BODY" >&2
fi
if [[ -f "$OUT_BODY" ]]; then
  cat "$OUT_BODY"
fi
EOF
chmod +x "$tmp/bin/cosign"

helper="$root/scripts/cosign-retry.sh"
image="ghcr.io/projectbluefin/ps-printer-app"
digest="sha256:fbbb41c841e3f266b1886b9b193744cf6add06596b88455fa20d4ece824b1e1e"
identity="https://github.com/projectbluefin/ps-printer-app/.github/workflows/registry-actions.yml@refs/heads/main"

# 1. Transient Rekor 500 during recursive signing (run 48783600672 / issue #220):
# fails twice, succeeds on attempt 3, forwards exact arguments, and preserves
# tlog diagnostics on stderr without polluting stdout.
printf 'Error: signing [%s@%s]: recursively signing: Post "https://rekor.sigstore.dev/api/v1/log/entries": giving up after 2 attempt(s): status 500: {"code":500,"message":"unexpected result from transparency log"}\n' \
  "$image" "$digest" > "$FAIL_ERR"
printf 'tlog entry created with index: 123456789\n' > "$ERR_BODY"
: > "$OUT_BODY"
echo 0 > "$COUNT"
: > "$LOG"
FAIL_TIMES=2 COSIGN_RETRY_DELAYS="0 0" \
  "$helper" sign --yes --recursive "${image}@${digest}" > "$tmp/out" 2> "$tmp/err"
[[ "$(cat "$COUNT")" -eq 3 ]] || { echo "expected 3 attempts, got $(cat "$COUNT")" >&2; exit 1; }
[[ ! -s "$tmp/out" ]] || { echo "sign wrote unexpected stdout" >&2; exit 1; }
grep -q 'tlog entry created with index: 123456789' "$tmp/err"
grep -q 'attempt 1/3 failed' "$tmp/err"
grep -q 'attempt 2/3 failed' "$tmp/err"
grep -qxF "cosign sign --yes --recursive ${image}@${digest}" "$LOG"

# 2. Transient signature propagation lag during `cosign verify`: fails once,
# succeeds on attempt 2, keeps JSON stdout clean for downstream pipes, and
# preserves exact bytes without trailing newline modification.
printf 'Error: no matching signatures: manifest unknown\n' > "$FAIL_ERR"
printf 'Verification for %s@%s -- ok\n' "$image" "$digest" > "$ERR_BODY"
printf '[{"critical":{"identity":{"docker-reference":"%s"}}}]' "$image" > "$OUT_BODY"
echo 0 > "$COUNT"
: > "$LOG"
FAIL_TIMES=1 COSIGN_RETRY_DELAYS="0 0" \
  "$helper" verify \
    --certificate-identity "$identity" \
    --certificate-oidc-issuer https://token.actions.githubusercontent.com \
    "${image}@${digest}" > "$tmp/out" 2> "$tmp/err"
[[ "$(cat "$COUNT")" -eq 2 ]] || { echo "expected 2 attempts for verify, got $(cat "$COUNT")" >&2; exit 1; }
cmp -s "$OUT_BODY" "$tmp/out" || { echo "verify stdout bytes were altered" >&2; exit 1; }
grep -q 'Verification for ' "$tmp/err"
grep -qxF "cosign verify --certificate-identity $identity --certificate-oidc-issuer https://token.actions.githubusercontent.com ${image}@${digest}" "$LOG"

# 3. Persistent signing failure fails closed with exact exit code and no stdout.
printf 'Error: signing failed: Rekor unavailable\n' > "$FAIL_ERR"
printf 'should not appear\n' > "$OUT_BODY"
echo 0 > "$COUNT"
rc=0
FAIL_TIMES=99 FAIL_RC=7 COSIGN_RETRY_DELAYS="0 0" \
  "$helper" sign --yes "${image}@${digest}" > "$tmp/out" 2> "$tmp/err" || rc=$?
[[ "$rc" -eq 7 ]] || { echo "expected exit 7 on persistent sign failure, got $rc" >&2; exit 1; }
[[ "$(cat "$COUNT")" -eq 3 ]] || { echo "expected 3 attempts on persistent sign failure, got $(cat "$COUNT")" >&2; exit 1; }
[[ ! -s "$tmp/out" ]] || { echo "failed sign wrote to stdout" >&2; exit 1; }
grep -q 'failed after 3 attempt(s) (exit 7)' "$tmp/err"
grep -q 'Rekor unavailable' "$tmp/err"

# 4. Persistent verification failure (e.g. wrong certificate identity) fails closed.
printf 'Error: no matching signatures: certificate identity does not match\n' > "$FAIL_ERR"
echo 0 > "$COUNT"
rc=0
FAIL_TIMES=99 FAIL_RC=1 COSIGN_RETRY_DELAYS="0 0" \
  "$helper" verify \
    --certificate-identity "$identity" \
    --certificate-oidc-issuer https://token.actions.githubusercontent.com \
    "${image}@${digest}" > "$tmp/out" 2> "$tmp/err" || rc=$?
[[ "$rc" -eq 1 ]] || { echo "expected exit 1 on persistent verify failure, got $rc" >&2; exit 1; }
[[ "$(cat "$COUNT")" -eq 3 ]] || { echo "expected 3 attempts on persistent verify failure, got $(cat "$COUNT")" >&2; exit 1; }
[[ ! -s "$tmp/out" ]] || { echo "failed verify wrote to stdout" >&2; exit 1; }
grep -q 'certificate identity does not match' "$tmp/err"

# 5. Empty COSIGN_RETRY_DELAYS performs a single attempt with zero retries.
echo 0 > "$COUNT"
rc=0
FAIL_TIMES=1 FAIL_RC=1 COSIGN_RETRY_DELAYS="" \
  "$helper" sign --yes "${image}@${digest}" > "$tmp/out" 2> "$tmp/err" || rc=$?
[[ "$rc" -eq 1 ]] || { echo "expected exit 1 with empty retry delays, got $rc" >&2; exit 1; }
[[ "$(cat "$COUNT")" -eq 1 ]] || { echo "expected 1 attempt with empty retry delays, got $(cat "$COUNT")" >&2; exit 1; }

# 6. Malformed CLI invocations and invalid COSIGN_RETRY_DELAYS exit 2
# immediately without calling cosign.
echo 0 > "$COUNT"
for bad in \
  "" \
  "sign" \
  "verify" \
  "login ghcr.io" \
  "--help"; do
  rc=0
  # shellcheck disable=SC2086
  "$helper" $bad >/dev/null 2>&1 || rc=$?
  [[ "$rc" -eq 2 ]] || { echo "expected exit 2 for '$bad', got $rc" >&2; exit 1; }
done
for bad_delay in "abc" "0 -1" "5 10s"; do
  rc=0
  COSIGN_RETRY_DELAYS="$bad_delay" "$helper" sign --yes "${image}@${digest}" >/dev/null 2>&1 || rc=$?
  [[ "$rc" -eq 2 ]] || { echo "expected exit 2 for COSIGN_RETRY_DELAYS='$bad_delay', got $rc" >&2; exit 1; }
done
[[ "$(cat "$COUNT")" -eq 0 ]] || { echo "malformed invocation called cosign" >&2; exit 1; }

echo 'cosign-retry OK'
