#!/usr/bin/env bash
# Orchestrate manual release surfaces.
#
# Language registries default to dry-run. Pass --publish to push.
# After registries, tag the workspace version and write the GitHub Release
# unless skipped. Distribution-point publish always needs --root and/or
# --server.
#
# Resume after Ctrl+C or failure:
#   make release-all FROM=npm
#   ./scripts/release/all.sh --publish --from tag --root ./prayers
#   ./scripts/release/all.sh --publish --only github
# Registry scripts also skip versions already on crates.io / npm / jsr / RubyGems,
# so a plain re-run of make release-all is safe after a mid-surface interrupt.
#
# Usage:
#   scripts/release/all.sh
#   scripts/release/all.sh --publish
#   scripts/release/all.sh --publish --root ./prayers --server URL
#   scripts/release/all.sh --publish --from npm
#   scripts/release/all.sh --publish --only tag
#   scripts/release/all.sh --skip-crates --skip-npm --skip-jsr --skip-rubygems --root ./prayers
#   scripts/release/all.sh --publish --skip-tag --skip-github
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=steps.sh
source "${SCRIPT_DIR}/steps.sh"

MODE="dry-run"
FROM_STEP=""
ONLY_STEP=""
SKIP_CRATES=0
SKIP_NPM=0
SKIP_JSR=0
SKIP_RUBYGEMS=0
SKIP_DISTRIBUTION=0
SKIP_TAG=0
SKIP_GITHUB=0
DISTRIBUTION_ARGS=()
CURRENT_STEP=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --publish)
      MODE="publish"
      shift
      ;;
    --dry-run)
      MODE="dry-run"
      shift
      ;;
    --from)
      FROM_STEP="$2"
      shift 2
      ;;
    --only)
      ONLY_STEP="$2"
      shift 2
      ;;
    --skip-crates)
      SKIP_CRATES=1
      shift
      ;;
    --skip-npm)
      SKIP_NPM=1
      shift
      ;;
    --skip-jsr)
      SKIP_JSR=1
      shift
      ;;
    --skip-rubygems)
      SKIP_RUBYGEMS=1
      shift
      ;;
    --skip-distribution)
      SKIP_DISTRIBUTION=1
      shift
      ;;
    --skip-tag)
      SKIP_TAG=1
      shift
      ;;
    --skip-github)
      SKIP_GITHUB=1
      shift
      ;;
    --root | --server | --signing-key)
      DISTRIBUTION_ARGS+=("$1" "$2")
      shift 2
      ;;
    -h | --help)
      sed -n '2,24p' "$0"
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

if [[ -n "${FROM_STEP}" && -n "${ONLY_STEP}" ]]; then
  echo "use either --from or --only, not both" >&2
  exit 2
fi
if [[ -n "${FROM_STEP}" ]]; then
  release_steps_validate "${FROM_STEP}" || exit 2
fi
if [[ -n "${ONLY_STEP}" ]]; then
  release_steps_validate "${ONLY_STEP}" || exit 2
fi

print_resume_hint() {
  if [[ "${CURRENT_STEP}" == "preflight" ]]; then return 0; fi
  local hint
  hint="$(release_steps_resume_hint "${CURRENT_STEP}")"
  if [[ -n "${hint}" ]]; then
    echo "resume: make release-all ${hint}" >&2
    echo "    or: ${SCRIPT_DIR}/all.sh --publish --from ${CURRENT_STEP}" >&2
  fi
}

on_interrupt() {
  echo "release interrupted during ${CURRENT_STEP:-unknown}" >&2
  print_resume_hint
  exit 130
}

on_error() {
  local status=$?
  echo "release failed during ${CURRENT_STEP:-unknown} (exit ${status})" >&2
  print_resume_hint
  exit "${status}"
}

trap on_interrupt INT TERM
trap on_error ERR

step_enabled() {
  local step="$1"
  local flag="$2"

  if [[ "${flag}" -ne 0 ]]; then
    return 1
  fi
  release_steps_should_run "${FROM_STEP}" "${ONLY_STEP}" "${step}"
}

run_step() {
  local step="$1"
  local enabled_flag="$2"
  shift 2

  if ! step_enabled "${step}" "${enabled_flag}"; then
    echo "skipping ${step} (${MODE})"
    return 0
  fi

  CURRENT_STEP="${step}"
  echo "==> release step: ${step}"
  "$@"
  CURRENT_STEP=""
}

run_distribution() {
  if [[ ${#DISTRIBUTION_ARGS[@]} -eq 0 ]]; then
    echo "skipping distribution publish (pass --root and/or --server to enable)"
    return 0
  fi
  if [[ "${MODE}" == "dry-run" ]]; then
    "${SCRIPT_DIR}/distribution.sh" --dry-run "${DISTRIBUTION_ARGS[@]}"
    return 0
  fi
  "${SCRIPT_DIR}/distribution.sh" "${DISTRIBUTION_ARGS[@]}"
}

REGISTRY_FLAG="--dry-run"
POST_FLAG="--dry-run"
if [[ "${MODE}" == "publish" ]]; then
  REGISTRY_FLAG="--publish"
  POST_FLAG="--publish"
fi

if [[ -n "${FROM_STEP}" ]]; then
  skipped="$(release_steps_skipped_before "${FROM_STEP}")"
  if [[ -n "${skipped}" ]]; then
    echo "resuming from ${FROM_STEP}; not running: ${skipped}"
  fi
fi
if [[ -n "${ONLY_STEP}" ]]; then
  echo "running only ${ONLY_STEP}"
fi

# Validate the selected distribution before any earlier irreversible step.
if [[ ${#DISTRIBUTION_ARGS[@]} -gt 0 ]] && step_enabled distribution "${SKIP_DISTRIBUTION}"; then
  CURRENT_STEP="preflight"
  "${SCRIPT_DIR}/distribution.sh" --dry-run "${DISTRIBUTION_ARGS[@]}"
  CURRENT_STEP=""
  if [[ "${MODE}" == "dry-run" ]]; then SKIP_DISTRIBUTION=1; fi
fi

run_step crates "${SKIP_CRATES}" "${SCRIPT_DIR}/crates.sh" "${REGISTRY_FLAG}"
run_step npm "${SKIP_NPM}" "${SCRIPT_DIR}/npm.sh" "${REGISTRY_FLAG}"
run_step jsr "${SKIP_JSR}" "${SCRIPT_DIR}/jsr.sh" "${REGISTRY_FLAG}"
run_step rubygems "${SKIP_RUBYGEMS}" "${SCRIPT_DIR}/rubygems.sh" "${REGISTRY_FLAG}"
run_step distribution "${SKIP_DISTRIBUTION}" run_distribution
run_step tag "${SKIP_TAG}" "${SCRIPT_DIR}/tag.sh" "${POST_FLAG}"
run_step github "${SKIP_GITHUB}" "${SCRIPT_DIR}/github.sh" "${POST_FLAG}"

trap - INT TERM ERR
echo "release orchestration finished (${MODE})"
