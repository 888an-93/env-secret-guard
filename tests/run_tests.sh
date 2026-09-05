#!/usr/bin/env bash
# Runs the guard against throwaway git repositories.
set -uo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(dirname "$HERE")
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
PASS=0
FAIL=0

check() {
  local label=$1 want=$2 got=$3
  if [ "$want" = "$got" ]; then
    PASS=$((PASS + 1))
    printf 'ok   %s\n' "$label"
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL %s (want %s, got %s)\n' "$label" "$want" "$got"
  fi
}

new_repo() {
  local dir=$1
  mkdir -p "$dir/lib" "$dir/hooks"
  cp "$ROOT/lib/patterns.toml" "$dir/lib/patterns.toml"
  cp "$ROOT/lib/guard.sh" "$dir/lib/guard.sh"
  cp "$ROOT/hooks/pre-commit" "$dir/hooks/pre-commit"
  git -C "$dir" init -q
}

stage() {
  local dir=$1 name=$2 body=$3
  printf '%s\n' "$body" > "$dir/$name"
  git -C "$dir" add -- "$name"
}

run_hook() {
  local dir=$1
  ( cd "$dir" && bash hooks/pre-commit ) >"$dir/hook.log" 2>&1
  printf '%s' "$?"
}

repo=$WORK/clean
new_repo "$repo"
stage "$repo" notes.txt 'release notes for the shell profile'
check "clean file passes" 0 "$(run_hook "$repo")"

repo=$WORK/aws
new_repo "$repo"
stage "$repo" app.env 'aws_key = "AKIAABCDEFGHIJKLMNOP"'
check "aws key blocks" 1 "$(run_hook "$repo")"

repo=$WORK/pem
new_repo "$repo"
stage "$repo" id.pem '-----BEGIN RSA PRIVATE KEY-----'
check "private key blocks" 1 "$(run_hook "$repo")"

repo=$WORK/allow
new_repo "$repo"
stage "$repo" app.env 'aws_key = "AKIAABCDEFGHIJKLMNOP" # guard:allow fixture'
check "allow marker passes" 0 "$(run_hook "$repo")"

repo=$WORK/generic
new_repo "$repo"
stage "$repo" config.sh 'export DB_PASSWORD=hunter2hunter2hunter2'
check "generic assignment blocks" 1 "$(run_hook "$repo")"

repo=$WORK/upper
new_repo "$repo"
stage "$repo" config.sh 'API_KEY = abcdefghijklmnop'
check "case-insensitive key names" 1 "$(run_hook "$repo")"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
