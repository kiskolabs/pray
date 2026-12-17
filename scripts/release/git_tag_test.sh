#!/usr/bin/env bash
# Prove git tag plan actions and annotated-tag message shape.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=git_tag.sh
source "${SCRIPT_DIR}/git_tag.sh"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

[[ "$(release_git_tag_name "1.28.0")" == "v1.28.0" ]] || fail "tag name adds v"
[[ "$(release_git_tag_name "v1.28.0")" == "v1.28.0" ]] || fail "tag name strips duplicate v"

[[ "$(release_git_tag_action "" "abc")" == "create" ]] || fail "missing tag creates"
[[ "$(release_git_tag_action "abc" "abc")" == "skip" ]] || fail "same commit skips"
[[ "$(release_git_tag_action "abc" "def")" == "conflict" ]] || fail "other commit conflicts"

section="$(
  cat <<'EOF'
## 1.28.0 (2026-12-16)

- First change.
- Second change.
EOF
)"
message="$(release_git_tag_message "1.28.0" "${section}")"
printf '%s\n' "${message}" | head -1 | grep -Fxq "pray 1.28.0" || fail "message title"
printf '%s\n' "${message}" | grep -Fq "First change." || fail "message keeps first bullet body"
printf '%s\n' "${message}" | grep -Fq "Second change." || fail "message keeps second bullet body"
printf '%s\n' "${message}" | grep -Fq "## 1.28.0" && fail "message must omit changelog heading"
printf '%s\n' "${message}" | grep -Eq '^- ' && fail "message must omit markdown list markers"

release_git_tag_local_commit() {
  case "$1" in
    v1.28.0) printf 'abc\n' ;;
    *) printf '\n' ;;
  esac
}

release_assert_git_tag_commit "v1.28.0" "abc" || fail "matching tag commit must pass"
if release_assert_git_tag_commit "v1.28.0" "def" 2>/dev/null; then
  fail "mismatched tag commit must fail"
fi
if release_assert_git_tag_commit "v9.9.9" "abc" 2>/dev/null; then
  fail "missing tag must fail"
fi

echo "git tag tests passed"
