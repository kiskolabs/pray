#!/usr/bin/env bash
# Orchestrate manual release surfaces.
#
# Language registries default to dry-run. Pass --publish to push.
# After registries, tag the workspace version and write the GitHub Release
# unless skipped. Distribution-point publish always needs --root and/or
# --server.
#
# Usage:
#   scripts/release/all.sh
#   scripts/release/all.sh --publish
#   scripts/release/all.sh --publish --root ./prayers --server URL
#   scripts/release/all.sh --skip-crates --skip-npm --skip-jsr --skip-rubygems --root ./prayers
#   scripts/release/all.sh --publish --skip-tag --skip-github
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MODE="dry-run"
SKIP_CRATES=0
SKIP_NPM=0
SKIP_JSR=0
SKIP_RUBYGEMS=0
SKIP_DISTRIBUTION=0
SKIP_TAG=0
SKIP_GITHUB=0
DISTRIBUTION_ARGS=()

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
      sed -n '2,16p' "$0"
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

REGISTRY_FLAG="--dry-run"
POST_FLAG="--dry-run"
if [[ "${MODE}" == "publish" ]]; then
  REGISTRY_FLAG="--publish"
  POST_FLAG="--publish"
fi

if [[ "${SKIP_CRATES}" -eq 0 ]]; then
  "${SCRIPT_DIR}/crates.sh" "${REGISTRY_FLAG}"
fi
if [[ "${SKIP_NPM}" -eq 0 ]]; then
  "${SCRIPT_DIR}/npm.sh" "${REGISTRY_FLAG}"
fi
if [[ "${SKIP_JSR}" -eq 0 ]]; then
  "${SCRIPT_DIR}/jsr.sh" "${REGISTRY_FLAG}"
fi
if [[ "${SKIP_RUBYGEMS}" -eq 0 ]]; then
  "${SCRIPT_DIR}/rubygems.sh" "${REGISTRY_FLAG}"
fi

if [[ "${SKIP_DISTRIBUTION}" -eq 0 ]]; then
  if [[ ${#DISTRIBUTION_ARGS[@]} -eq 0 ]]; then
    echo "skipping distribution publish (pass --root and/or --server to enable)"
  elif [[ "${MODE}" == "dry-run" ]]; then
    "${SCRIPT_DIR}/distribution.sh" --dry-run "${DISTRIBUTION_ARGS[@]}"
  else
    # Bash 3.2 with set -u treats "${empty[@]}" as unbound; pass no extra flags.
    "${SCRIPT_DIR}/distribution.sh" "${DISTRIBUTION_ARGS[@]}"
  fi
fi

if [[ "${SKIP_TAG}" -eq 1 ]]; then
  echo "skipping git tag (${MODE})"
else
  "${SCRIPT_DIR}/tag.sh" "${POST_FLAG}"
fi

if [[ "${SKIP_GITHUB}" -eq 1 ]]; then
  echo "skipping GitHub Release (${MODE})"
else
  "${SCRIPT_DIR}/github.sh" "${POST_FLAG}"
fi

echo "release orchestration finished (${MODE})"
