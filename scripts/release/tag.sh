#!/usr/bin/env bash
# Create and push the annotated git tag for the workspace version.
#
# Usage:
#   scripts/release/tag.sh              # dry-run workspace version at HEAD
#   scripts/release/tag.sh --publish    # create tag if needed and push
#   scripts/release/tag.sh --version 1.28.0 --commit SHA --publish
#
# Default remote is origin. Override with --remote or PRAY_RELEASE_GIT_REMOTE.
# github.com push URLs are required; other mirrors on the same remote are
# best-effort. Push must succeed on github.com before github.sh --verify-tag.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
# shellcheck source=changelog.sh
source "${SCRIPT_DIR}/changelog.sh"
# shellcheck source=git_tag.sh
source "${SCRIPT_DIR}/git_tag.sh"
# shellcheck source=git_remote.sh
source "${SCRIPT_DIR}/git_remote.sh"

ROOT="$(release_repo_root)"
CHANGELOG="${ROOT}/CHANGELOG.md"
VERSION="$(release_read_workspace_version "${ROOT}")"
MODE="dry-run"
REMOTE="${PRAY_RELEASE_GIT_REMOTE:-origin}"
COMMIT=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --publish) MODE="publish"; shift ;;
    --dry-run) MODE="dry-run"; shift ;;
    --version) VERSION="$2"; shift 2 ;;
    --commit) COMMIT="$2"; shift 2 ;;
    --remote) REMOTE="$2"; shift 2 ;;
    -h | --help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

VERSION="${VERSION#v}"
TAG="$(release_git_tag_name "${VERSION}")"

cd "${ROOT}"
[[ -f "${CHANGELOG}" ]] || { echo "missing ${CHANGELOG}" >&2; exit 2; }
release_changelog_has_version "${CHANGELOG}" "${VERSION}" || {
  echo "no CHANGELOG section for ${VERSION}" >&2
  exit 2
}

if [[ -z "${COMMIT}" ]]; then
  COMMIT="$(release_git_head_commit)"
fi
COMMIT="$(git rev-parse "${COMMIT}")"
EXISTING="$(release_git_tag_local_commit "${TAG}")"
ACTION="$(release_git_tag_action "${EXISTING}" "${COMMIT}")"
NOTES="$(release_changelog_section "${CHANGELOG}" "${VERSION}")"
MESSAGE="$(release_git_tag_message "${VERSION}" "${NOTES}")"

echo "mode: ${MODE}"
echo "tag: ${TAG}"
echo "commit: ${COMMIT}"
echo "remote: ${REMOTE}"
echo "action: ${ACTION}"
echo "message:"
printf '%s\n' "${MESSAGE}"

if [[ "${ACTION}" == "conflict" ]]; then
  echo "tag ${TAG} already points at ${EXISTING}" >&2
  exit 2
fi

if [[ "${MODE}" != "publish" ]]; then
  echo "git tag dry-run finished"
  exit 0
fi

if [[ "${ACTION}" == "create" ]]; then
  if ! release_confirm "Create and push annotated tag ${TAG}?"; then
    echo "refused git tag publish; release remains incomplete without ${TAG}" >&2
    exit 2
  fi
  printf '%s\n' "${MESSAGE}" | git tag -a "${TAG}" "${COMMIT}" -F -
else
  echo "tag ${TAG} already at ${COMMIT}"
fi

release_git_push_tag_to_remote "${REMOTE}" "${TAG}"
release_assert_git_tag_commit "${TAG}" "${COMMIT}"
echo "git tag publish finished"
