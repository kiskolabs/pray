# frozen_string_literal: true

require "fileutils"
require "open3"
require "tmpdir"

TOOLS = {
  "rust" => ["target/debug/pray"], "ruby" => ["ruby", "rubygems/pray-cli/bin/pray"],
  "typescript" => ["node", "npmjs/pray-cli/bin/pray.js"]
}.freeze

def invoke(tool, root, *args, with_path: true, home: nil)
  env = {"PRAY_NO_VERSION_CHECK" => "1", "PRAY_CACHE" => File.join(root, "cache")}
  env.merge!("PRAY_USER_HOME" => home, "PRAY_HOME" => home) if home
  argv = TOOLS.fetch(tool).map { |arg| arg.include?("/") ? File.absolute_path(arg) : arg }
  argv += ["--path", root] if with_path
  out, err, status = Open3.capture3(env, *argv, *args, chdir: root)
  raise "#{tool} terminated: #{err}" unless status.exited? && (0..8).cover?(status.exitstatus)

  [status.exitstatus, out, err]
end
