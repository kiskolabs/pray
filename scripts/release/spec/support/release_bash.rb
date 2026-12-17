# frozen_string_literal: true

require "open3"
require "shellwords"

module ReleaseBash
  def release_dir
    # spec/support -> scripts/release
    File.expand_path("../..", __dir__)
  end

  def repo_root
    # spec/support -> repository root
    File.expand_path("../../../..", __dir__)
  end

  def bash_run(*sources, body, env: {})
    source_lines = sources.map do |name|
      "source #{Shellwords.escape(File.join(release_dir, name))}"
    end
    script = (source_lines + [body]).join("\n")
    Open3.capture2e(env, "bash", "-c", script, chdir: repo_root)
  end

  def bash_stdout(*sources, body, env: {})
    output, status = bash_run(*sources, body, env: env)
    raise "bash failed (#{status.exitstatus}): #{output}" unless status.success?

    output.chomp
  end

  def bash_status(*sources, body, env: {})
    _output, status = bash_run(*sources, body, env: env)
    status
  end
end
