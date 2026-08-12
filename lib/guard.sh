#!/usr/bin/env bash
# Core scanning logic for env-secret-guard.
# Sourced by hooks/pre-commit and by the test harness.

set -u

GUARD_ALLOW_MARKER=${GUARD_ALLOW_MARKER:-guard:allow}
GUARD_MAX_FINDINGS=${GUARD_MAX_FINDINGS:-25}
GUARD_HITS=0
GUARD_MATCH_ID=""
GUARD_MATCH_SEVERITY=""

GUARD_RULE_IDS=()
GUARD_RULE_PATTERNS=()
GUARD_RULE_SEVERITIES=()
GUARD_RULE_FLAGS=()

guard_die() {
  printf 'env-secret-guard: %s\n' "$1" >&2
  exit "${2:-1}"
}

guard_require_git() {
  if ! command -v git >/dev/null 2>&1; then
    guard_die "git is not on PATH" 3
  fi
  if ! git rev-parse --git-dir >/dev/null 2>&1; then
    guard_die "not inside a git work tree" 3
  fi
}

_guard_push_rule() {
  local id=$1 pattern=$2 severity=$3 flags=$4
  [ -n "$id" ] || return 0
  [ -n "$pattern" ] || return 0
  GUARD_RULE_IDS+=("$id")
  GUARD_RULE_PATTERNS+=("$pattern")
  GUARD_RULE_SEVERITIES+=("$severity")
  GUARD_RULE_FLAGS+=("$flags")
}

guard_load_rules() {
  local file=$1 line
  local id="" pattern="" severity="block" flags=""

  GUARD_RULE_IDS=()
  GUARD_RULE_PATTERNS=()
  GUARD_RULE_SEVERITIES=()
  GUARD_RULE_FLAGS=()

  [ -r "$file" ] || guard_die "cannot read rule file: $file" 4

  while IFS= read -r line || [ -n "$line" ]; do
    if [[ $line =~ ^[[:space:]]*# ]] || [[ -z ${line//[[:space:]]/} ]]; then
      continue
    fi
    if [[ $line == '[[rule]]' ]]; then
      _guard_push_rule "$id" "$pattern" "$severity" "$flags"
      id=""
      pattern=""
      severity="block"
      flags=""
      continue
    fi
    if [[ $line == "id = "* ]]; then
      id=${line#id = }
      id=${id//\'/}
    elif [[ $line == "pattern = "* ]]; then
      pattern=${line#pattern = }
      pattern=${pattern//\'/}
    elif [[ $line == "severity = "* ]]; then
      severity=${line#severity = }
      severity=${severity//\'/}
    elif [[ $line == "flags = "* ]]; then
      flags=${line#flags = }
      flags=${flags//\'/}
    fi
  done < "$file"

  _guard_push_rule "$id" "$pattern" "$severity" "$flags"
  [ "${#GUARD_RULE_IDS[@]}" -gt 0 ]
}

guard_scan_line() {
  local text=$1 candidate i
  for i in "${!GUARD_RULE_IDS[@]}"; do
    candidate=$text
    if [[ ${GUARD_RULE_FLAGS[$i]} == *i* ]]; then
      candidate=${text,,}
    fi
    if [[ $candidate =~ ${GUARD_RULE_PATTERNS[$i]} ]]; then
      GUARD_MATCH_ID=${GUARD_RULE_IDS[$i]}
      GUARD_MATCH_SEVERITY=${GUARD_RULE_SEVERITIES[$i]}
      return 0
    fi
  done
  return 1
}

guard_scan_staged() {
  local path=${1:-.}
  local line file="" lineno=0 text header

  GUARD_HITS=0
  while IFS= read -r line; do
    if [[ $line == "+++ "* ]]; then
      if [[ $line == "+++ b/"* ]]; then
        file=${line#+++ b/}
      else
        file=""
      fi
      lineno=0
      continue
    fi
    if [[ $line == "@@ "* ]]; then
      header=${line#* +}
      header=${header%% *}
      header=${header%%,*}
      lineno=$((header - 1))
      continue
    fi
    if [[ $line != "+"* ]]; then
      continue
    fi
    lineno=$((lineno + 1))
    text=${line#+}
    if [[ $text == *"$GUARD_ALLOW_MARKER"* ]]; then
      continue
    fi
    if guard_scan_line "$text"; then
      if [ "$GUARD_MATCH_SEVERITY" = "warn" ]; then
        printf '%s:%s  note: %s\n' "$file" "$lineno" "$GUARD_MATCH_ID"
        continue
      fi
      GUARD_HITS=$((GUARD_HITS + 1))
      printf '%s:%s  %s: %s\n' "$file" "$lineno" "$GUARD_MATCH_SEVERITY" "$GUARD_MATCH_ID"
      if [ "$GUARD_HITS" -ge "$GUARD_MAX_FINDINGS" ]; then
        printf 'env-secret-guard: stopping after %s findings\n' "$GUARD_MAX_FINDINGS"
        break
      fi
    fi
  done < <(git diff --cached --unified=0 --no-color --no-ext-diff -- "$path")

  [ "$GUARD_HITS" -eq 0 ]
}

guard_main() {
  local path=${1:-.}
  guard_require_git
  guard_load_rules "${GUARD_PATTERNS:?rule file path is not set}" || guard_die "no rules parsed from $GUARD_PATTERNS" 4
  if guard_scan_staged "$path"; then
    printf 'env-secret-guard: %s rule(s) checked, nothing staged looks secret\n' "${#GUARD_RULE_IDS[@]}"
    return 0
  fi
  printf '\nenv-secret-guard: %s finding(s) blocked\n' "$GUARD_HITS" >&2
  printf 'Rotate the value, drop it from the index, or append "%s" for fixtures.\n' "$GUARD_ALLOW_MARKER" >&2
  return 1
}
