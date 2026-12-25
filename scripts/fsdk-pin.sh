#!/usr/bin/env bash
set -euo pipefail

# Print "<fsdk-version> <fsdk-commit>" for the freedesktop-sdk release that
# fsdk-containers builds on at the given commit, read from its
# elements/freedesktop-sdk.bst junction (ref: freedesktop-sdk-<version>-<n>-g<sha>).
# registry-actions.yml uses it to stamp the io.projectbluefin.fsdk.* labels on
# the published image; tests/source-pins.sh uses it to prove a junction bump
# still names an FSDK release.
#
# The fetch is retried so a brief GitHub outage does not fail a check or a
# publish. FSDK_PIN_RETRY_DELAYS overrides the sleep seconds between attempts
# (default: "2 5 10", up to 4 attempts; empty means a single attempt).
usage() { echo "usage: $0 <fsdk-containers commit> [remote]" >&2; exit 2; }
[[ $# -ge 1 && $# -le 2 ]] || usage
commit="$1"
remote="${2:-https://github.com/projectbluefin/fsdk-containers.git}"
[[ "$commit" =~ ^[0-9a-f]{40}$ ]] || usage

read -r -a delays <<< "${FSDK_PIN_RETRY_DELAYS-2 5 10}"
for d in "${delays[@]}"; do
  [[ "$d" =~ ^[0-9]+([.][0-9]+)?$ ]] || {
    printf 'fsdk-pin: invalid retry delay: %s\n' "$d" >&2
    exit 2
  }
done
total=$(( ${#delays[@]} + 1 ))

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
git -C "$tmp" init -q
attempt=1
while true; do
  rc=0
  git -C "$tmp" fetch -q --depth 1 "$remote" "$commit" || rc=$?
  [[ "$rc" -ne 0 ]] || break
  if [[ "$attempt" -ge "$total" ]]; then
    printf 'fsdk-pin: fetching fsdk-containers %s failed after %d attempt(s) (exit %d)\n' \
      "${commit:0:12}" "$total" "$rc" >&2
    exit "$rc"
  fi
  delay="${delays[$((attempt - 1))]}"
  printf 'fsdk-pin: fetch attempt %d/%d failed (exit %d); retrying in %ss\n' \
    "$attempt" "$total" "$rc" "$delay" >&2
  sleep "$delay"
  attempt=$((attempt + 1))
done
ref="$(git -C "$tmp" show FETCH_HEAD:elements/freedesktop-sdk.bst | sed -n -E 's/^ *ref: *(.*)$/\1/p' | head -n1)"
if [[ ! "$ref" =~ ^freedesktop-sdk-([0-9]+\.[0-9]+(\.[0-9]+)?)-[0-9]+-g([0-9a-f]{40})$ ]]; then
  printf 'fsdk-containers %s: freedesktop-sdk.bst ref "%s" is not freedesktop-sdk-<version>-<n>-g<commit>\n' \
    "${commit:0:12}" "$ref" >&2
  exit 1
fi
printf '%s %s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[3]}"
