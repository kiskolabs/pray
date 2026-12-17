#!/usr/bin/env bash
# Ordered release-all surfaces for --from / --only resume.
#
# Re-running make release-all still skips already-published registry versions.
# --from skips earlier surfaces without probing them. --only runs one surface.
set -euo pipefail

RELEASE_STEPS=(
  crates
  npm
  jsr
  rubygems
  distribution
  tag
  github
)

release_steps_list() {
  printf '%s\n' "${RELEASE_STEPS[@]}"
}

release_steps_index() {
  local want="$1"
  local index=0
  local step
  for step in "${RELEASE_STEPS[@]}"; do
    if [[ "${step}" == "${want}" ]]; then
      printf '%s\n' "${index}"
      return 0
    fi
    index=$((index + 1))
  done
  return 1
}

release_steps_validate() {
  local step="$1"
  if release_steps_index "${step}" >/dev/null; then
    return 0
  fi
  echo "unknown release step: ${step}" >&2
  echo "known steps: ${RELEASE_STEPS[*]}" >&2
  return 2
}

# True when step should run for the given --from / --only selection.
# --from and --only together is an error.
release_steps_should_run() {
  local from_step="$1"
  local only_step="$2"
  local step="$3"
  local from_index
  local step_index

  if [[ -n "${from_step}" && -n "${only_step}" ]]; then
    echo "use either --from or --only, not both" >&2
    return 2
  fi
  release_steps_validate "${step}" || return 2
  step_index="$(release_steps_index "${step}")"

  if [[ -n "${only_step}" ]]; then
    release_steps_validate "${only_step}" || return 2
    [[ "${step}" == "${only_step}" ]]
    return $?
  fi
  if [[ -n "${from_step}" ]]; then
    release_steps_validate "${from_step}" || return 2
    from_index="$(release_steps_index "${from_step}")"
    [[ "${step_index}" -ge "${from_index}" ]]
    return $?
  fi
  return 0
}

release_steps_skipped_before() {
  local from_step="$1"
  local from_index
  local index=0
  local step
  local skipped=()

  [[ -n "${from_step}" ]] || return 0
  from_index="$(release_steps_index "${from_step}")" || return 2
  for step in "${RELEASE_STEPS[@]}"; do
    if [[ "${index}" -ge "${from_index}" ]]; then
      break
    fi
    skipped+=("${step}")
    index=$((index + 1))
  done
  if [[ ${#skipped[@]} -gt 0 ]]; then
    printf '%s\n' "${skipped[*]}"
  fi
}

# Makefile-oriented resume fragment, e.g. FROM=npm
release_steps_resume_hint() {
  local step="$1"
  [[ -n "${step}" ]] || return 0
  release_steps_validate "${step}" >/dev/null || return 0
  printf 'FROM=%s\n' "${step}"
}
