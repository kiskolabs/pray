#!/usr/bin/env bash
# Annotated version-tag helpers for release cuts.
#
# Tag name is vX.Y.Z. Create points at HEAD. An existing tag at the same
# commit is a skip; a tag at another commit is a conflict.
set -euo pipefail

release_git_tag_name() {
  local version="$1"
  printf 'v%s\n' "${version#v}"
}

release_git_tag_action() {
  local tag_commit="$1"
  local head_commit="$2"
  if [[ -z "${tag_commit}" ]]; then
    printf 'create\n'
    return 0
  fi
  if [[ "${tag_commit}" == "${head_commit}" ]]; then
    printf 'skip\n'
    return 0
  fi
  printf 'conflict\n'
}

release_git_tag_message() {
  local version="$1"
  local section="$2"
  local body
  body="$(
    printf '%s\n' "${section}" | awk '
      NR == 1 && $1 == "##" { next }
      /^[ \t]*$/ { if (started) blank = 1; next }
      {
        started = 1
        if (blank) { print ""; blank = 0 }
        sub(/^- /, "")
        print
      }
    '
  )"
  printf 'pray %s\n' "${version#v}"
  if [[ -n "${body}" ]]; then
    printf '\n%s\n' "${body}"
  fi
}

release_git_tag_local_commit() {
  local tag="$1"
  git rev-parse -q --verify "${tag}^{commit}" 2>/dev/null || true
}

release_git_head_commit() {
  git rev-parse HEAD
}

release_assert_git_tag_commit() {
  local tag="$1"
  local expected="$2"
  local target
  target="$(release_git_tag_local_commit "${tag}")"
  if [[ -z "${target}" ]]; then
    echo "missing annotated tag ${tag} (expected ${expected})" >&2
    return 2
  fi
  if [[ "${target}" != "${expected}" ]]; then
    echo "tag ${tag} points at ${target}, expected ${expected}" >&2
    return 2
  fi
}
