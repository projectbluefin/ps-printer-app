#!/usr/bin/env bash
set -euo pipefail

# Run `cosign sign` or `cosign verify` with bounded retry and backoff so
# transient Sigstore/Rekor HTTP 5xx errors or GHCR signature propagation delays
# do not abort a release publish, while persistent signing or verification
# failures still fail closed with cosign's exit code and diagnostics.
#
# Usage:
#   scripts/cosign-retry.sh <sign|verify> <cosign-args...>
#
# COSIGN_RETRY_DELAYS overrides the sleep seconds between attempts
# (default: "5 10 20 30 60", up to 6 attempts).
usage() {
  echo "usage: $0 <sign|verify> <cosign-args...>" >&2
  exit 2
}

[[ $# -ge 2 ]] || usage
subcmd="$1"
case "$subcmd" in
  sign|verify) ;;
  *)
    printf 'cosign-retry: unsupported subcommand: %s\n' "$subcmd" >&2
    usage
    ;;
esac

delays=(5 10 20 30 60)
if [[ "${COSIGN_RETRY_DELAYS+set}" == "set" ]]; then
  read -r -a delays <<< "$COSIGN_RETRY_DELAYS"
fi
if [[ ${#delays[@]} -gt 0 ]]; then
  for d in "${delays[@]}"; do
    [[ "$d" =~ ^[0-9]+([.][0-9]+)?$ ]] || {
      printf 'cosign-retry: invalid retry delay: %s\n' "$d" >&2
      exit 2
    }
  done
fi
total=$(( ${#delays[@]} + 1 ))

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
out="$tmp/out"
err="$tmp/err"

attempt=1
while true; do
  rc=0
  cosign "$@" >"$out" 2>"$err" || rc=$?
  if [[ "$rc" -eq 0 ]]; then
    if [[ -s "$err" ]]; then
      cat "$err" >&2
    fi
    if [[ -s "$out" ]]; then
      cat "$out"
    fi
    exit 0
  fi

  if [[ "$attempt" -ge "$total" ]]; then
    printf 'cosign-retry: cosign %s failed after %d attempt(s) (exit %d):\n' \
      "$subcmd" "$total" "$rc" >&2
    if [[ -s "$err" ]]; then
      cat "$err" >&2
    elif [[ -s "$out" ]]; then
      cat "$out" >&2
    fi
    exit "$rc"
  fi

  delay="${delays[$((attempt - 1))]}"
  printf 'cosign-retry: cosign %s attempt %d/%d failed (exit %d); retrying in %ss\n' \
    "$subcmd" "$attempt" "$total" "$rc" "$delay" >&2
  if [[ -s "$err" ]]; then
    cat "$err" >&2
  elif [[ -s "$out" ]]; then
    cat "$out" >&2
  fi
  sleep "$delay"
  attempt=$((attempt + 1))
done
