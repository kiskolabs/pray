# frozen_string_literal: true

def adopt_fork(tool, root, origin, spec, history, env)
  commit = fixture_git(origin, "rev-parse", "HEAD")
  fixture_git(origin, "tag", "initial")
  local = File.join(root, "fork/vendor/review")
  FileUtils.mkdir_p(local)
  skill = File.join(local, "SKILL.md")
  dropped = File.join(local, "details.md")
  lock = File.join(root, "Prayfile.lock")
  dest = File.join(root, "AGENTS.md")
  edit = history.fetch("independent_local_edit")
  File.write(skill, edit)
  File.binwrite(File.join(local, "extra.bin"), "\xff\x00".b)
  template = File.read(spec).sub('"local.md"', '"local.md", "vendor/review/details.md"')
  pin = ->(value) { File.write(spec, template.sub('branch: "main"', value)) }
  snapshot = lambda do
    [skill, dropped, spec, lock, dest, File.join(local, "extra.bin")].map do |path|
      File.symlink?(path) ? File.readlink(path) : (File.binread(path) if File.exist?(path))
    end
  end
  refuse = lambda do |*args|
    before = snapshot.call
    run(tool, root, *args, success: false, env: env)
    raise "refusal wrote project files" unless before == snapshot.call
  end
  ['branch: "main"', 'tag: "initial"'].each do |selector|
    pin.call(selector)
    refuse.call("install", "--adopt")
  end
  File.write(skill, history.fetch("base").fetch("SKILL.md"))
  refuse.call("install", "--adopt")
  pin.call(%(rev: "#{commit}"))
  refuse.call("install", "--adopt", "--dry-run")
  refuse.call("install", "--adopt", "--check")
  refuse.call("apply", "--adopt")
  File.write(skill, edit)
  pin.call(%(commit: "#{commit}"))
  run(tool, root, "install", success: false, env: env) do |error|
    raise "missing recovery guidance" unless error.include?("install --adopt") && error.include?("commit")
  end
  raise "plain import wrote files" if File.exist?(lock) || File.read(skill) != edit || File.exist?(dropped)
  refuse.call("install", "--adopt", "--locked")
  refuse.call("install", "--frozen", "--adopt")
  File.symlink("SKILL.md", dropped)
  refuse.call("install", "--adopt")
  File.unlink(dropped)
  File.symlink("fork/local.md", dest)
  refuse.call("install", "--adopt")
  File.unlink(dest)
  manifest = File.join(root, "Prayfile")
  original = File.read(manifest)
  other = File.join(root, "other")
  FileUtils.cp_r(File.join(root, "fork"), other)
  other_spec = File.join(other, "fork.prayspec")
  other_text = template.sub("sample/fork", "sample/other")
  File.write(other_spec, other_text)
  File.write(manifest, original.sub("\nend", "\n  pray \"sample/other\", path: \"other\"\nend"))
  refuse.call("install", "--adopt")
  raise "partial mixed import" unless File.read(other_spec) == other_text
  File.write(manifest, original)
  run(tool, root, "install", "--adopt", env: env)
  check = lambda do |expected|
    raise "edit lost" unless File.read(skill) == expected && File.read(dest).include?(expected.strip)
    raise "restored deletion" if File.exist?(dropped) || File.read(spec).include?("details.md")
    raise "unlisted file changed" unless File.binread(File.join(local, "extra.bin")) == "\xff\x00".b
    raise "bad file list" unless File.read(spec).include?('"local.md"') && File.read(spec).include?('"vendor/review/SKILL.md"')
  end
  check.call(edit)
  raise "unlisted file added" if File.read(spec).include?("extra.bin")
  record = PerfectTOML.load_file(lock).fetch("package").first.fetch("git_upstream")
  raise "wrong base" unless record.fetch("commit") == commit
  saved = snapshot.call
  run(tool, root, "install", env: env)
  run(tool, root, "verify", "--strict", env: env)
  run(tool, root, "install", "--frozen", "--offline", env: env)
  refuse.call("install", "--adopt")
  raise "replay changed fork" unless saved == snapshot.call

  remote = File.join(origin, "skills/review")
  File.write(File.join(remote, "SKILL.md"), history.fetch("upstream").fetch("SKILL.md"))
  revision = commit_catalog(origin, "Independent upstream edit")
  File.write(spec, File.read(spec).sub(commit, revision))
  run(tool, root, "update", "sample/fork", env: env)
  check.call(history.fetch("merged"))
  File.write(File.join(remote, "details.md"), "Changed upstream\n")
  next_revision = commit_catalog(origin, "Conflict with local deletion")
  File.write(spec, File.read(spec).sub(revision, next_revision))
  refuse.call("update", "sample/fork")

  # Absence alone is a deletion only under explicit adoption, including the rev alias.
  File.unlink(lock)
  File.unlink(dest)
  File.write(skill, history.fetch("base").fetch("SKILL.md"))
  pin.call(%(rev: "#{commit}"))
  run(tool, root, "install", "--offline", "--adopt", env: env)
  check.call(history.fetch("base").fetch("SKILL.md"))
  File.unlink(lock)
  pin.call(%(commit: "#{commit}"))
  run(tool, root, "install", env: env)
  raise "plain import did not restore missing file" unless File.read(dropped) == history.fetch("base").fetch("details.md")

  # A previously imported fork keeps its base while a new sibling is adopted.
  File.write(spec, File.read(spec).sub(%(commit: "#{commit}"), 'branch: "main"'))
  File.write(other_spec, other_text.sub('branch: "main"', %(commit: "#{commit}")))
  File.write(manifest, original.sub("\nend", "\n  pray \"sample/other\", path: \"other\"\nend"))
  run(tool, root, "install", "--adopt", env: env)
  entries = PerfectTOML.load_file(lock).fetch("package")
  raise "changed the locked base" unless entries.size == 2 && entries.all? { |p| p.dig("git_upstream", "commit") == commit }
  raise "lost sibling edit" unless File.read(File.join(other, "vendor/review/SKILL.md")) == edit
  run(tool, root, "verify", "--strict", env: env)
end
