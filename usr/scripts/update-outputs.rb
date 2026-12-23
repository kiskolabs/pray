# frozen_string_literal: true

require_relative "adopt-fork"

def update_outputs(tool, kind)
  Dir.mktmpdir do |root|
    fixture = "fixtures/resolver/git-path-fork"
    FileUtils.cp_r(File.join(fixture, "fork"), root)
    origin = File.join(root, "origin")
    directory = File.join(origin, "skills/review")
    FileUtils.mkdir_p(directory)
    history = JSON.parse(File.read(File.join(fixture, "history.json")))
    history.fetch("base").each { |name, text| File.write(File.join(directory, name), text) }
    File.write(File.join(directory, "kept.md"), "Initial bytes") if kind == "prune"
    fixture_git(origin, "init", "-q", "-b", "main")
    commit_catalog(origin, "First revision")
    env = {
      "PRAY_HOME" => File.join(root, "home"),
      "GIT_CONFIG_COUNT" => "3", "GIT_CONFIG_KEY_0" => "url.file://#{origin}.insteadOf",
      "GIT_CONFIG_VALUE_0" => "https://pray-git.f1a7c92e/skills.git",
      "GIT_CONFIG_KEY_1" => "protocol.allow", "GIT_CONFIG_VALUE_1" => "never",
      "GIT_CONFIG_KEY_2" => "protocol.file.allow", "GIT_CONFIG_VALUE_2" => "always"
    }
    spec = File.join(root, "fork/fork.prayspec")
    File.write(spec, File.read(spec).sub(%r{https://[^"]+}, "file://#{origin}")) unless tool == :rust
    recipe = File.read(File.join(fixture, "Prayfile"))
    case kind
    when "file"
      recipe = %(prayfile "1"\npray "sample/fork", path: "fork", file: "SKILL.md"\n)
      File.write(spec, File.read(spec).sub('"fragment"', '"file"'))
    when "tree", "prune"
      recipe = recipe.sub('compose "AGENTS.md"', 'tree "skills"')
      File.write(spec, File.read(spec).sub('"fragment"', '"folder"').sub("review/SKILL.md", "review"))
    end
    File.write(File.join(root, "Prayfile"), recipe)
    if kind == "adopt"
      adopt_fork(tool, root, origin, spec, history, env)
      next
    end
    if kind == "file"
      mapped = File.join(root, "fork/vendor/review/SKILL.md")
      FileUtils.mkdir_p(File.dirname(mapped))
      bytes = history.fetch("base").fetch("SKILL.md")
      File.write(mapped, "Local header\n#{bytes}")
      %w[plan install].each do |command|
        run(tool, root, "--no-input", command, success: false, env: env) do |error|
          raise "unexpected first import refusal" unless error.include?("SKILL.md")
        end
        raise "overwrote local file" unless File.read(mapped) == "Local header\n#{bytes}"
        raise "created lock on refusal" if File.exist?(File.join(root, "Prayfile.lock"))
      end
      File.write(mapped, bytes)
      run(tool, root, "--no-input", "plan", env: env)
    end
    run(tool, root, "--no-input", "install", env: env)
    destinations = PerfectTOML.load_file(File.join(root, "Prayfile.lock")).fetch("provisioned", []).map { |file| file["path"] }
    destinations << "AGENTS.md" if kind == "compose"
    raise "missing fixture destinations" if destinations.empty?

    paths = %w[Prayfile Prayfile.lock fork/fork.prayspec fork/vendor/review/SKILL.md fork/vendor/review/details.md] + destinations
    if kind == "prune"
      kept = destinations.find { |path| path.end_with?("/kept.md") }
      File.write(File.join(root, kept), "Local bytes")
      paths << "fork/vendor/review/kept.md"
      FileUtils.mv(File.join(directory, "kept.md"), root)
      FileUtils.mv(File.join(directory, "details.md"), root)
    end
    snapshot = lambda do
      paths.to_h do |path|
        file = File.join(root, path)
        [path, File.exist?(file) ? File.binread(file) : nil]
      end
    end
    before = snapshot.call
    File.write(File.join(directory, "SKILL.md"), history.fetch("upstream").fetch("SKILL.md"))
    commit_catalog(origin, "Change upstream exports")
    args = ["update", "sample/fork"]
    plain = run(tool, root, "--no-input", *args, "--dry-run", env: env)
    latest = run(tool, root, "--no-input", *args, "--latest", "--dry-run", env: env)
    diff = run(tool, root, "--no-input", *args, "--dry-run", "--diff", env: env)
    plan = JSON.parse(run(tool, root, "--no-input", *args, "--dry-run", "--json", env: env))
    raise "preview wrote files" unless before == snapshot.call
    raise "missing fork diff" unless diff.include?(kind == "prune" ? "vendor/review/details.md" : "vendor/review/SKILL.md")
    [plain, diff].each { |text| raise "wrong plan ID" unless text.lines.last.chomp == "plan: #{plan.fetch("plan_id")}" }
    applied = run(tool, root, "--no-input", *args, "--expect", plan.fetch("plan_id"), env: env)
    after = snapshot.call
    changed = destinations.select { |path| before.fetch(path) != after.fetch(path) }.sort
    if kind == "prune"
      raise "wrong deletion" unless after[kept] == "Local bytes" && changed.size == 2 && changed.count { |path| after[path].nil? } == 1
    else
      raise "expected one changed output" unless changed.one?
    end
    [plain, latest, diff, applied].each do |text|
      prefix = "rendered files affected: "
      summary = text.lines.filter_map { |line| line.strip.delete_prefix(prefix) if line.strip.start_with?(prefix) }
      raise "wrong destination summary #{summary.inspect}, expected #{changed}" unless summary == [changed.join(", ")]

      actions = text.lines.reject { |line| line.include?("affected:") || line.include?("vendor/review") }
      changed.each do |path|
        raise "missing action for #{path}" unless actions.any? { |line| line.include?(path) }
      end
    end
    unchanged = run(tool, root, "--no-input", *args, "--dry-run", env: env)
    raise "unchanged outputs reported" unless unchanged.include?("rendered files affected: none")
    run(tool, root, "--no-input", "install", "--locked", env: env)
    raise "replay changed project" unless after == snapshot.call
  end
end
