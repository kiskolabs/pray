# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require "tmpdir"

RSpec.describe "release RubyGems environment isolation" do
  it "ignores parent Bundler activation and user gem paths" do
    Dir.mktmpdir("pray-release-gems") do |fixture|
      package_dir = File.join(fixture, "pray-cli")
      FileUtils.mkdir_p(package_dir)
      gemfile = File.join(repo_root, "rubygems/pray-cli/Gemfile")

      body = <<~BASH
        export GEM_HOME=#{Shellwords.escape(File.join(fixture, "shared-gems"))}
        export GEM_PATH=#{Shellwords.escape("#{File.join(fixture, "shared-gems")}:#{File.join(fixture, "other-ruby-gems")}")}
        export BUNDLE_PATH=#{Shellwords.escape(File.join(fixture, "shared-bundle"))}
        export BUNDLE_USER_HOME=#{Shellwords.escape(File.join(fixture, "shared-bundler-home"))}
        export BUNDLE_APP_CONFIG=#{Shellwords.escape(File.join(fixture, "shared-bundler-config"))}
        export BUNDLE_GEMFILE=#{Shellwords.escape(gemfile)}
        export RUBYOPT="-rbundler/setup"

        cd #{Shellwords.escape(fixture)}
        release_configure_ruby_environment "pray-cli"

        case "${GEM_HOME}" in
          #{Shellwords.escape(package_dir)}/tmp/release-gems/*) ;;
          *) echo "GEM_HOME is not isolated: ${GEM_HOME}" >&2; exit 1 ;;
        esac
        [[ "${GEM_PATH}" == "${GEM_HOME}" ]] || { echo "GEM_PATH leaked" >&2; exit 1; }
        [[ "${BUNDLE_PATH}" == "${GEM_HOME}" ]] || { echo "BUNDLE_PATH leaked" >&2; exit 1; }
        [[ "${BUNDLE_USER_HOME}" == "${GEM_HOME}/.bundler" ]] || { echo "BUNDLE_USER_HOME leaked" >&2; exit 1; }
        [[ "${BUNDLE_APP_CONFIG}" == "${GEM_HOME}/.bundler-app-config" ]] || { echo "BUNDLE_APP_CONFIG leaked" >&2; exit 1; }
        [[ -z "${BUNDLE_GEMFILE:-}" ]] || { echo "BUNDLE_GEMFILE still set" >&2; exit 1; }
        [[ -d "${GEM_HOME}" ]] || { echo "release gem home missing" >&2; exit 1; }

        ruby -e 'expected = File.realpath(ENV.fetch("GEM_HOME")); actual = Gem.path.map { |path| File.realpath(path) }; abort "unexpected Gem.path" unless actual == [expected]'
      BASH

      output, status = bash_run("common.sh", body)
      expect(status).to be_success, output
    end
  end
end
