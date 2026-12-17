#!/usr/bin/env bash
# Shared helpers for manual release scripts.
set -euo pipefail

release_repo_root() {
  local script_dir
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  cd "${script_dir}/../.." && pwd
}

release_read_workspace_version() {
  local root="$1"
  sed -n 's/^version = "\(.*\)"/\1/p' "${root}/Cargo.toml" | head -1
}

release_read_gem_version() {
  local root="$1"
  ruby -e 'load ARGV[0]; puts Pray::VERSION' "${root}/rubygems/pray-cli/lib/pray/version.rb"
}

release_require_command() {
  local name="$1"
  if ! command -v "${name}" >/dev/null 2>&1; then
    echo "missing required command: ${name}" >&2
    exit 2
  fi
}

release_configure_ruby_environment() {
  local package_dir="$1"
  local ruby_build
  package_dir="$(cd "${package_dir}" && pwd)"

  # Drop parent `bundle exec` activation so isolated Gem.path is authoritative.
  unset BUNDLE_GEMFILE || true
  if [[ -n "${RUBYOPT:-}" ]]; then
    RUBYOPT="${RUBYOPT//-rbundler\/setup/}"
    RUBYOPT="${RUBYOPT//-rbundler/}"
    RUBYOPT="${RUBYOPT#"${RUBYOPT%%[![:space:]]*}"}"
    RUBYOPT="${RUBYOPT%"${RUBYOPT##*[![:space:]]}"}"
    if [[ -z "${RUBYOPT}" ]]; then
      unset RUBYOPT
    else
      export RUBYOPT
    fi
  fi

  ruby_build="$(
    ruby -rrbconfig -e '
      parts = [RUBY_ENGINE, RUBY_VERSION, RUBY_PATCHLEVEL, RbConfig::CONFIG.fetch("arch")]
      print parts.join("-").gsub(/[^0-9A-Za-z._-]/, "_")
    '
  )"

  export GEM_HOME="${package_dir}/tmp/release-gems/${ruby_build}"
  export GEM_PATH="${GEM_HOME}"
  export BUNDLE_PATH="${GEM_HOME}"
  export BUNDLE_USER_HOME="${GEM_HOME}/.bundler"
  export BUNDLE_APP_CONFIG="${GEM_HOME}/.bundler-app-config"
  mkdir -p "${GEM_HOME}" "${BUNDLE_USER_HOME}" "${BUNDLE_APP_CONFIG}"
}

release_assert_version_alignment() {
  local root="$1"
  local version="$2"
  local npm_version
  local gem_version

  npm_version="$(
    node -e 'console.log(JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).version)' \
      "${root}/npmjs/pray-core/package.json"
  )"
  npm_cli_version="$(
    node -e 'console.log(JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).version)' \
      "${root}/npmjs/pray-cli/package.json"
  )"
  gem_version="$(
    ruby -e 'load ARGV[0]; puts Pray::VERSION' "${root}/rubygems/pray-cli/lib/pray/version.rb"
  )"

  if [[ "${npm_version}" != "${version}" ]]; then
    echo "npm pray-core version ${npm_version} does not match workspace ${version}" >&2
    exit 2
  fi
  if [[ "${npm_cli_version}" != "${version}" ]]; then
    echo "npm pray-cli version ${npm_cli_version} does not match workspace ${version}" >&2
    exit 2
  fi
  if [[ "${gem_version}" != "${version}" ]]; then
    echo "gem version ${gem_version} does not match workspace ${version}" >&2
    exit 2
  fi

  local ts_version
  ts_version="$(
    sed -n 's/^export const PACKAGE_VERSION = "\(.*\)";/\1/p' \
      "${root}/npmjs/pray-core/src/lockfile/types.ts" | head -1
  )"
  if [[ "${ts_version}" != "${version}" ]]; then
    echo "TypeScript PACKAGE_VERSION ${ts_version} does not match workspace ${version}" >&2
    exit 2
  fi
}

release_confirm() {
  local prompt="$1"
  if [[ "${PRAY_RELEASE_YES:-}" == "1" ]]; then
    return 0
  fi
  printf '%s [y/N] ' "${prompt}"
  local answer
  read -r answer
  [[ "${answer}" == "y" || "${answer}" == "Y" ]]
}

# shellcheck source=changelog.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/changelog.sh"
# shellcheck source=versions.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/versions.sh"
