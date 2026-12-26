# frozen_string_literal: true

ENV["BUNDLE_GEMFILE"] = File.expand_path("../../rubygems/pray-cli/Gemfile", __dir__)
require "bundler/setup"
require "perfect_toml"
require "digest"
require "fileutils"
require "json"
require "open3"
require "tmpdir"
require_relative "analysis-matrix"
require_relative "frequency-matrix"
require_relative "input-contract"
require_relative "input-fork"
require_relative "input-leaves"
require_relative "owner-check"
require_relative "recovery-check"
require_relative "render-transitions"
require_relative "registry-check"
require_relative "starter-matrix"
require_relative "span-model"
require_relative "update-scope"

TOOLS = {
  rust: [(ARGV == ["pressure"]) ? "target/release/pray" : "target/debug/pray"],
  ruby: ["ruby", "rubygems/pray-cli/bin/pray"],
  typescript: ["node", "npmjs/pray-cli/bin/pray.js"]
}.freeze
FIXTURES = %w[compose-fragment provisioned inputs registry-distribution tarball-package git-distribution].freeze

def run(tool, root, *args, success: true, exit_code: nil, env: {})
  env = {"PRAY_NO_VERSION_CHECK" => "1", "PRAY_CACHE" => File.join(root, "cache")}.merge(env)
  out, err, status = Open3.capture3(env, *TOOLS.fetch(tool), "--path", root, *args)
  unless status.success? == success && (!exit_code || status.exitstatus == exit_code)
    raise "#{tool} #{args.join(" ")} exited #{status.exitstatus}: #{err} #{out}"
  end
  yield err if block_given?
  out
end

def fixture(name)
  Dir.mktmpdir do |root|
    compose = %w[compose-fragment provisioned].include?(name)
    source = compose ? "render/compose-fragment" : "resolver/#{name}"
    source = "render/inputs" if name == "inputs"
    FileUtils.cp_r("fixtures/#{source}/.", root)
    if name == "provisioned"
      spec = File.join(root, "packages/base/base.prayspec")
      File.write(spec, File.read(spec).sub('"fragment"', '"file"'))
      File.write(File.join(root, "Prayfile"), <<~PRAY)
        prayfile "1"
        pray "sample/base", path: "packages/base", export: "note", file: "INSTRUCTIONS.md"
      PRAY
    end
    yield root, File.join(root, "Prayfile.lock"), File.join(root, "INSTRUCTIONS.md")
  end
end

def portability(name, writer)
  fixture(name) do |root, lock, dest|
    run(writer, root, "install")
    expected = [File.binread(lock), File.binread(dest)]
    raise "input bytes differ" if name == "inputs" && expected.last != File.binread("testdata/shared/inputs/expected.txt")
    ids = []
    TOOLS.each_key do |reader|
      run(reader, root, "verify", "--strict")
      if name == "inputs"
        ids << input_plan_ids(reader, root)
      elsif name == "compose-fragment"
        ids << JSON.parse(run(reader, root, "update", "--dry-run", "--json")).fetch("plan_id")
      end
      run(reader, root, "install", "--frozen")
      run(reader, root, "install", "--locked")
      run(reader, root, "install")
      raise "#{reader} rewrote #{writer} output" unless [File.binread(lock), File.binread(dest)] == expected
    end
    raise "inconsistent IDs for the same lock" if ids.uniq.size > 1
  end
end

def adoption(tool)
  fixture("compose-fragment") do |root, lock, dest|
    ["Local notes\n", "<!-- pray:unknown1 -->\nnotes\n<!-- pray:unknown1 -->\n"].each do |text|
      File.write(dest, text)
      %w[plan install].each do |command|
        run(tool, root, command, success: false)
        raise "refusal changed project" unless File.read(dest) == text && !File.exist?(lock)
      end
    end
    File.write(dest, "")
    run(tool, root, "install")
    original = File.binread(dest)
    File.rename(lock, "#{lock}.saved")
    File.binwrite(dest, original.sub("Keep the lock", "Local edit"))
    run(tool, root, "install", success: false)
    raise "marker granted ownership" unless File.read(dest).include?("Local edit") && !File.exist?(lock)
    File.binwrite(dest, original)
    run(tool, root, "install")
    raise "identical adoption" unless File.binread(dest) == original
    manifest = File.join(root, "Prayfile")
    File.write(manifest, File.read(manifest).sub("INSTRUCTIONS.md", "SECOND.md"))
    second = File.join(root, "SECOND.md")
    File.write(second, "Local notes")
    run(tool, root, "install", success: false)
    raise "wrong target" unless File.read(second) == "Local notes"
  end
end

def invalid_lock(tool)
  fixture("compose-fragment") do |root, lock, dest|
    run(tool, root, "install")
    bytes = File.binread(lock)
    original = File.binread(dest)
    altered = bytes.sub(/tree_hash = "sha256:[a-f0-9]{64}/, 'tree_hash = "sha256:' + "0" * 64)
    raise "missing hash" if bytes == altered
    [bytes.sub(/^open_line = \d+$/, "open_line = 0"), bytes.sub(/^dependencies = .*$/, "")].each do |malformed|
      raise "fixture lacks required lock field" if malformed == bytes
      File.binwrite(lock, malformed)
      %w[plan render install].each do |command|
        run(tool, root, command, success: false, exit_code: 2)
        raise "invalid lock changed project" unless File.binread(lock) == malformed && File.binread(dest) == original
      end
    end
    ["invalid [", altered, bytes.sub(/^generated_by = .*$/, 'generated_by = ""')].each do |invalid|
      File.binwrite(lock, invalid)
      run(tool, root, "install", "--frozen", success: false)
      raise "frozen mutated files" unless File.binread(lock) == invalid && File.binread(dest) == original
    end
    missing = bytes.sub(/^generated_by = .*$/, "")
    File.binwrite(lock, missing)
    File.write(dest, "Local notes")
    run(tool, root, "install", success: false)
    raise "incomplete lock granted ownership" unless File.read(dest) == "Local notes" && File.binread(lock) == missing
  end
end

def replace_markers(tool)
  fixture("compose-fragment") do |root, _, dest|
    run(tool, root, "install")
    old = File.read(dest)
    File.write(dest, "Local heading\n#{old}Local footer\n")
    spec = File.join(root, "packages/base/base.prayspec")
    File.write(spec, File.read(spec).sub('"note" =>', '"renamed" =>'))
    run(tool, root, "install")
    fresh = File.read(dest)
    raise "old ID retained" if fresh.include?(old.lines.first)
    raise "lost notes" unless fresh.start_with?("Local heading\n") && fresh.end_with?("Local footer\n")
    run(tool, root, "install", "--frozen")
    manifest = File.join(root, "Prayfile")
    File.write(File.join(root, "extra.md"), "Extra\n")
    File.write(manifest, File.read(manifest).sub("  pray ", "  pray \"extra.md\"\n  pray "))
    run(tool, root, "install")
    raise "lost heading when adding a marker" unless File.read(dest).start_with?("Local heading\n")
  end
end

def unchanged_update(tool)
  fixture("compose-fragment") do |root, lock, dest|
    run(tool, root, "install")
    original = "# operator annotation\n" + File.binread(lock).sub(/^generated_by = .*$/, 'generated_by = "pray example"')
    before = JSON.parse(run(tool, root, "update", "--dry-run", "--json")).fetch("plan_id")
    File.binwrite(lock, original)
    after = JSON.parse(run(tool, root, "update", "--dry-run", "--json")).fetch("plan_id")
    raise "ID ignored raw lock bytes" if after == before
    run(tool, root, "install", "--frozen")
    run(tool, root, "update", "--expect", after)
    raise "rewrote equivalent lock" unless original == File.binread(lock)
    run(tool, root, "render")
    raise "render rewrote equivalent lock" unless original == File.binread(lock)
    File.write(dest, "damaged output\n")
    run(tool, root, "install")
    raise "failed to restore owned output" if File.read(dest).include?("damaged output")
  end
end

def preview(tool)
  fixture("compose-fragment") do |root, lock, dest|
    run(tool, root, "install")
    original = [File.binread(lock), File.binread(dest)]
    [[], ["--latest"]].each do |flags|
      args = ["update", "--dry-run", *flags]
      text = run(tool, root, *args)
      report = JSON.parse(run(tool, root, *args, "--json"))
      plan = report.fetch("plan")
      id = Digest::SHA256.hexdigest(JSON.generate(plan))[0, 24]
      raise "different preview ID" unless text.include?(id) && report.fetch("plan_id") == id
      raise "wrong input" unless plan.fetch("lock_before") == Digest::SHA256.hexdigest(original.first)
      raise "incomplete" unless report.fetch("version") == 1 && report.fetch("omitted_paths").zero? && !report.fetch("conflicts")
      failed = JSON.parse(run(tool, root, *args, "--json", "--expect", "0" * 24, success: false))
      raise "applicable on failure" unless failed.fetch("plan_id").nil? && failed.fetch("plan").nil? && failed.fetch("error")
      run(tool, root, *args, "--json", "--diff", success: false)
    end
    raise "preview mutated files" unless original == [File.binread(lock), File.binread(dest)]
  end
end

def nested_export(tool)
  fixture("compose-fragment") do |root, lock, dest|
    File.write(File.join(root, "packages/base/exports/note.md"), "<!-- pray:badc0ffe -->\nInner\n<!-- pray:badc0ffe -->\n")
    %w[plan install].each do |command|
      run(tool, root, command, success: false)
      raise "accepted nested markers" if File.exist?(dest) || File.exist?(lock)
    end
  end
end

def damaged_markers(tool)
  fixture("compose-fragment") do |root, lock, dest|
    run(tool, root, "install")
    original = File.binread(dest)
    before = File.binread(lock)
    [original.sub("Keep the lock", "Local edit"), original.sub("Keep the lock", "Local edit") + original,
      original.lines.first + original, original.sub("Keep", "<!-- pray:other -->\nKeep")].each do |bad|
      File.binwrite(dest, bad)
      [%w[verify --strict], %w[plan], %w[install]].each do |args|
        run(tool, root, *args, success: false)
        raise "damaged markers lost content" unless [File.binread(lock), File.binread(dest)] == [before, bad]
      end
    end
  end
end

def redirected_provision(tool)
  fixture("provisioned") do |root, _, _|
    recipe = File.join(root, "Prayfile")
    File.write(recipe, File.read(recipe).sub("INSTRUCTIONS.md", "sub/INSTRUCTIONS.md"))
    run(tool, root, "install")
    File.rename(File.join(root, "sub"), File.join(root, "other"))
    File.symlink("other", File.join(root, "sub"))
    run(tool, root, "verify", "--strict", success: false)
  end
end

def redirected_target(tool)
  fixture("compose-fragment") do |root, lock, dest|
    run(tool, root, "install")
    Dir.mktmpdir do |other|
      FileUtils.mv(dest, other)
      File.symlink(other, File.join(root, "redirect"))
      File.write(lock, File.read(lock).sub('target = "INSTRUCTIONS.md"', 'target = "redirect/INSTRUCTIONS.md"'))
      _, err, status = Open3.capture3({"PRAY_NO_VERSION_CHECK" => "1"}, *TOOLS.fetch(tool), "--path", root, "verify", "--strict")
      raise "redirect not refused" unless !status.success? && err.match?(/symbolic link|symlink/)
    end
  end
end

if ARGV == ["fragment-recovery"]
  TOOLS.each_key { |tool| fragment_recovery(tool) }
  exit
end
if ARGV == ["pressure"]
  require_relative "registry-pressure"
  registry_pressure
  exit
end
if ARGV.empty? || ARGV == ["inspect"]
  inspect_span
  puts "locked span OK"
  exit unless ARGV.empty?
end
failures = []
TOOLS.each_key do |tool|
  (ARGV.empty? ? FIXTURES + %w[starter publisher mixed analysis analysis-edge frequency input-contract input-leaves input-selection input-fork input-removal registry parents search branches local selected cross compatible missing replaced all file tree prune compose adopt downloads withdrawal package-base offline spans owner recovery reconcile adoption invalid preview unchanged markers damaged redirected provision-link nested] : ARGV).each do |name|
    case name
    when "starter" then starter_matrix(tool)
    when "publisher" then publisher_matrix(tool)
    when "mixed" then mixed_ownership(tool)
    when "analysis" then analysis_matrix(tool)
    when "analysis-edge" then analysis_edge(tool)
    when "frequency" then frequency_matrix(tool)
    when "input-leaves" then input_leaves(tool)
    when "input-fork" then input_fork(tool)
    when "input-removal" then input_removal(tool)
    when "input-selection" then input_selection(tool)
    when "input-contract" then input_contract(tool)
    when "file", "tree", "prune", "compose", "adopt" then update_outputs(tool, name)
    when "branches" then branch_checks(tool)
    when "local", "selected", "cross", "compatible", "missing", "replaced", "all" then named_update(tool, name.to_sym)
    when "package-base" then package_base_recovery(tool)
    when "offline" then offline_metadata(tool)
    when "spans" then span_matrix(tool)
    when "registry", "parents", "search", "withdrawal", "downloads" then registry_checks(tool, name)
    when "reconcile" then render_transitions(tool)
    when "owner" then check_owner_recovery(tool)
    when "recovery" then recovery_prefixes(tool)
    when "adoption" then adoption(tool)
    when "provision-link" then redirected_provision(tool)
    when "nested" then nested_export(tool)
    when "damaged" then damaged_markers(tool)
    when "redirected" then redirected_target(tool)
    when "markers" then replace_markers(tool)
    when "unchanged" then unchanged_update(tool)
    when "preview" then preview(tool)
    when "invalid" then invalid_lock(tool)
    else portability(name, tool)
    end
    puts "#{tool} #{name} OK"
  rescue RuntimeError => error
    failures << "#{tool} #{name}: #{error}"
    warn failures.last
  end
end
exit 1 unless failures.empty?
