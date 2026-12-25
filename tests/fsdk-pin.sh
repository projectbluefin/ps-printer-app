#!/usr/bin/env bash
set -euo pipefail

# Host-only test for scripts/fsdk-pin.sh: a fetch that fails briefly is retried,
# a lasting failure still fails after a bounded number of attempts, and only the
# pin reaches stdout. The remote is local, so it needs no network.
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { cat "$tmp/err" >&2; printf 'fsdk-pin test: %s\n' "$*" >&2; exit 1; }

fsdk_sha=0123456789abcdef0123456789abcdef01234567
remote="$tmp/remote"
g() { git -C "$remote" -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false "$@"; }
git init -q "$remote"
g config uploadpack.allowAnySHA1InWant true
mkdir "$remote/elements"
printf 'ref: freedesktop-sdk-26.08.4-0-g%s\n' "$fsdk_sha" > "$remote/elements/freedesktop-sdk.bst"
g add elements
g commit -qm release
release="$(g rev-parse HEAD)"
printf 'ref: main\n' > "$remote/elements/freedesktop-sdk.bst"
g commit -qam unreadable
unreadable="$(g rev-parse HEAD)"

# A git whose first $FAIL_TIMES fetches fail as an outage does; every other
# call goes to the real git. sleep only records the delay it was given.
REAL_GIT="$(command -v git)"
export REAL_GIT COUNT="$tmp/count" SLEEPS="$tmp/sleeps"
mkdir "$tmp/bin"
cat > "$tmp/bin/git" <<'EOF'
#!/usr/bin/env bash
if [[ "${3:-}" == fetch ]]; then
  count=$(( $(< "$COUNT") + 1 ))
  echo "$count" > "$COUNT"
  if [[ "$count" -le "$FAIL_TIMES" ]]; then
    echo 'fatal: The requested URL returned error: 503' >&2
    exit 128
  fi
fi
exec "$REAL_GIT" "$@"
EOF
cat > "$tmp/bin/sleep" <<'EOF'
#!/usr/bin/env bash
echo "$1" >> "$SLEEPS"
EOF
chmod +x "$tmp/bin/git" "$tmp/bin/sleep"

# run <failing fetches> <commit>: sets rc, attempts and sleeps.
run() {
  echo 0 > "$COUNT"
  : > "$SLEEPS"
  rc=0
  FAIL_TIMES="$1" PATH="$tmp/bin:$PATH" "$root/scripts/fsdk-pin.sh" "$2" "file://$remote" \
    > "$tmp/out" 2> "$tmp/err" || rc=$?
  attempts="$(< "$COUNT")"
  sleeps="$(paste -sd' ' "$SLEEPS")"
}

# expect <case> <exit code> <attempts> <delays>
expect() {
  [[ "$rc" -eq "$2" && "$attempts" -eq "$3" && "$sleeps" == "$4" ]] \
    || fail "$1: exit $rc, $attempts attempt(s), delays '$sleeps'; expected exit $2, $3 attempt(s), delays '$4'"
}

unset FSDK_PIN_RETRY_DELAYS
run 0 "$release"
expect 'no outage' 0 1 ''

run 2 "$release"
expect 'brief outage' 0 3 '2 5'
[[ "$(< "$tmp/out")" == "26.08.4 $fsdk_sha" ]] || fail "wrong stdout after a retry: $(< "$tmp/out")"

run 99 "$release"
expect 'lasting outage' 128 4 '2 5 10'
[[ ! -s "$tmp/out" ]] || fail 'printed a pin although every fetch failed'
grep -q 'error: 503' "$tmp/err" || fail "git's own error was lost"

# A fetched commit whose release cannot be read is not an outage.
run 0 "$unreadable"
expect 'unreadable release' 1 1 ''

export FSDK_PIN_RETRY_DELAYS=''
run 99 "$release"
expect 'retries disabled' 128 1 ''

export FSDK_PIN_RETRY_DELAYS='2 soon'
run 0 "$release"
expect 'invalid delay' 2 0 ''

echo 'fsdk-pin retry OK'
