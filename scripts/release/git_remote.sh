#!/usr/bin/env bash
# Push-URL helpers for release tag publish.
#
# When a remote lists github.com and other mirrors, github.com must succeed;
# other mirrors are best-effort so a secondary SSH failure cannot block the
# GitHub Release step that follows tag publish.
set -euo pipefail

# True when a push URL targets github.com (HTTPS or SSH).
release_git_url_is_github() {
  local url="$1"
  case "${url}" in
    *github.com*) return 0 ;;
    *) return 1 ;;
  esac
}

# Reorder push URLs so github.com destinations come first.
# Keeps relative order within each group. Reads URLs on stdin.
release_git_order_tag_push_urls() {
  local url
  local github_urls=()
  local other_urls=()
  while IFS= read -r url; do
    [[ -n "${url}" ]] || continue
    if release_git_url_is_github "${url}"; then
      github_urls+=("${url}")
    else
      other_urls+=("${url}")
    fi
  done
  if [[ ${#github_urls[@]} -gt 0 ]]; then
    printf '%s\n' "${github_urls[@]}"
  fi
  if [[ ${#other_urls[@]} -gt 0 ]]; then
    printf '%s\n' "${other_urls[@]}"
  fi
}

# List push URLs for a remote name, or echo a literal URL/path once.
release_git_list_push_urls() {
  local remote="$1"
  case "${remote}" in
    *://* | git@* | /* | ./* | ../*)
      printf '%s\n' "${remote}"
      return 0
      ;;
  esac
  if git remote get-url --push --all "${remote}" >/dev/null 2>&1; then
    git remote get-url --push --all "${remote}"
    return 0
  fi
  git remote get-url "${remote}"
}

# Thin wrapper so tests can stub the network push.
release_git_push_ref() {
  local destination="$1"
  local ref="$2"
  git push "${destination}" "${ref}"
}

# Push an annotated tag. When the remote lists github.com and other mirrors,
# require every github.com URL and treat non-github mirrors as best-effort.
# A remote with no github.com URL still requires every listed URL.
release_git_push_tag_to_remote() {
  local remote="$1"
  local tag="$2"
  local url
  local urls
  local has_github=0
  local github_ok=0

  urls="$(release_git_list_push_urls "${remote}")"
  if [[ -z "${urls}" ]]; then
    echo "no push URL for remote ${remote}" >&2
    return 2
  fi
  urls="$(printf '%s\n' "${urls}" | release_git_order_tag_push_urls)"
  while IFS= read -r url; do
    [[ -n "${url}" ]] || continue
    if release_git_url_is_github "${url}"; then
      has_github=1
      break
    fi
  done <<< "${urls}"

  while IFS= read -r url; do
    [[ -n "${url}" ]] || continue
    if release_git_url_is_github "${url}"; then
      echo "==> git push ${url} ${tag}"
      if ! release_git_push_ref "${url}" "${tag}"; then
        echo "github tag push failed: ${url}" >&2
        return 1
      fi
      github_ok=1
      continue
    fi
    if [[ "${has_github}" -eq 1 ]]; then
      echo "==> git push ${url} ${tag} (mirror)"
      if ! release_git_push_ref "${url}" "${tag}"; then
        echo "warn: mirror tag push failed: ${url}" >&2
      fi
      continue
    fi
    echo "==> git push ${url} ${tag}"
    if ! release_git_push_ref "${url}" "${tag}"; then
      echo "tag push failed: ${url}" >&2
      return 1
    fi
  done <<< "${urls}"

  if [[ "${has_github}" -eq 1 && "${github_ok}" -eq 0 ]]; then
    echo "no github.com push URL succeeded for ${tag}" >&2
    return 1
  fi
  return 0
}
