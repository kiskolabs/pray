# frozen_string_literal: true

require_relative "update-outputs"

def fixture_git(directory, *args)
  out, err, status = Open3.capture3("git", "-C", directory, "-c", "user.name=Fixture",
    "-c", "user.email=fixture@example.invalid", "-c", "commit.gpgsign=false", *args)
  raise err unless status.success?

  out.strip
end

def commit_catalog(directory, message)
  fixture_git(directory, "add", "-A")
  fixture_git(directory, "commit", "--allow-empty", "-qm", message)
  fixture_git(directory, "rev-parse", "HEAD")
end

def publish_catalog(directory, catalog)
  FileUtils.mkdir_p(directory)
  RegistryModel.build(directory, catalog: catalog)
  origin = File.join(directory, "distribution")
  fixture_git(origin, "init", "-q", "-b", "main")
  fixture_git(origin, "config", "commit.gpgsign", "false")
  fixture_git(origin, "config", "user.name", "Fixture")
  fixture_git(origin, "config", "user.email", "fixture@example.invalid")
  commit_catalog(origin, "Initial releases")
  origin
end

def publish_release(directory, name, version, edges = {})
  RegistryModel.write_package(directory, name, version, {name => {version => edges}})
  File.write(File.join(directory, "Prayfile"), %(prayfile "1"\npray "sample/#{name}", path: "#{name}"\n))
  run(:rust, directory, "publish", "--root", File.join(directory, "distribution"))
end

def named_update(tool, scenario)
  Dir.mktmpdir do |workspace|
    base = {"1.0.0" => {}}
    primary = File.join(workspace, "primary")
    first = publish_catalog(primary, "c" => base, "a" => {"1.0.0" => {"c" => "1.0.0"}}, "b" => base)
    second = File.join(workspace, "other")
    other = publish_catalog(second, "z" => base, "c" => base)
    root = File.join(workspace, "project")
    FileUtils.mkdir_p(File.join(root, "local"))
    RegistryModel.write_package(root, "local", "1.0.0", "local" => base)
    File.write(File.join(root, "Prayfile"), <<~MANIFEST)
      prayfile "1"
      source "sample", "git+file://#{first}"
      source "other", "git+file://#{other}"
      compose "A.md" do
        #{%(pray "sample/c", source: "other") if scenario == :cross}
        pray "sample/a"
        pray "sample/b", source: "sample"
        pray "sample/z", source: "other"
        pray "sample/local", path: "local"
      end
    MANIFEST
    run(tool, root, "install")
    paths = %w[Prayfile Prayfile.lock A.md].map { |file| File.join(root, file) }
    snapshot = -> { paths.map { |path| File.binread(path) } }
    RegistryModel.write_package(root, "local", "1.1.0", "local" => {"1.1.0" => {}}) if scenario == :local
    before = snapshot.call
    lock = -> { PerfectTOML.load_file(paths[1]) }
    old = lock.call
    File.write(File.join(other, "README"), "Unrelated change\n")
    publish_release(second, "c", "1.1.0") if scenario == :cross
    commit_catalog(other, "Move unrelated catalog")
    publish_release(primary, "b", "1.1.0") if scenario == :selected
    publish_release(primary, "c", "1.1.0")
    rule = {cross: "~> 1.1.0", compatible: "~> 1.0"}.fetch(scenario, "1.1.0")
    publish_release(primary, "a", "1.1.0", "c" => rule)
    if scenario == :compatible
      only_new = publish_catalog(File.join(workspace, "only-new"), "c" => {"1.1.0" => {}})
      index = "v1/packages/sample/c.json"
      FileUtils.cp(File.join(only_new, index), File.join(first, index))
    end
    if scenario == :replaced
      replacement = File.join(workspace, "replacement")
      FileUtils.mkdir_p(File.join(replacement, "b"))
      RegistryModel.write_package(replacement, "b", "1.0.0", "b" => base)
      File.write(File.join(replacement, "b/note.md"), "Different bytes\n")
      File.write(File.join(replacement, "Prayfile"), %(prayfile "1"\npray "sample/b", path: "b"\n))
      run(:rust, replacement, "publish", "--root", File.join(replacement, "distribution"))
      FileUtils.cp_r(File.join(replacement, "distribution/."), first)
    end
    FileUtils.mv(File.join(first, "v1/packages/sample/b.json"), primary) if scenario == :missing
    head = commit_catalog(first, "Publish new releases")
    args = ["update"]
    args << ((scenario == :local) ? "sample/local" : "sample/a") unless scenario == :all
    if %i[replaced missing compatible].include?(scenario)
      [[], ["--dry-run"], ["--dry-run", "--json"]].reverse_each do |flags|
        result = run(tool, root, *args, *flags, success: false)
        raise "issued a plan" if flags.include?("--json") && JSON.parse(result)["plan_id"]
        raise "refusal wrote project" unless before == snapshot.call
      end
      next
    end
    preview = JSON.parse(run(tool, root, *args, "--dry-run", "--json"))
    raise "preview wrote project" unless before == snapshot.call

    if scenario == :cross
      pins = preview.fetch("plan").fetch("packages").to_h { |entry| [entry["name"], entry["to"]["version"]] }
      raise "plan omits changed dependency: #{pins}" unless pins == {"sample/a" => "1.1.0", "sample/c" => "1.1.0"}
      publish_release(second, "c", "1.1.1")
      commit_catalog(other, "Change required dependency after preview")
      run(tool, root, *args, "--expect", preview.fetch("plan_id"), success: false)
      raise "stale dependency plan wrote project" unless before == snapshot.call

      preview = JSON.parse(run(tool, root, *args, "--dry-run", "--json"))
    end
    run(tool, root, *args, "--expect", preview.fetch("plan_id"))
    updated = lock.call
    packages = updated.fetch("package").to_h { |entry| [entry["name"], entry] }
    allowed = (scenario == :local) ? %w[sample/local] : %w[sample/a sample/c]
    old.fetch("package").each do |entry|
      next if scenario == :all || allowed.include?(entry["name"])

      raise "unselected package changed" unless entry == packages.fetch(entry["name"])
    end
    if scenario == :local
      raise "local package stayed pinned" unless packages.fetch("sample/local")["version"] == "1.1.0"
    end
    sources = updated.fetch("source").to_h { |source| [source["name"], source] }
    old.fetch("source").each do |source|
      name = source.fetch("name")
      expected = if %i[all cross].include?(scenario) || (scenario != :local && name == "sample")
        (name == "sample") ? head : fixture_git(other, "rev-parse", "HEAD")
      else
        source.fetch("revision")
      end
      raise "wrong revision for #{name}" unless sources.fetch(name)["revision"] == expected
    end
    %w[sample/a sample/c].each do |name|
      wanted = (scenario == :local) ? "1.0.0" : "1.1.0"
      wanted = "1.1.1" if scenario == :cross && name == "sample/c"
      raise "wrong version for #{name}" unless packages.fetch(name)["version"] == wanted
    end
    accepted = snapshot.call
    if scenario == :selected
      FileUtils.mv(File.join(root, ".pray/cache"), File.join(workspace, "old-packages"))
      FileUtils.mv(File.join(root, "cache"), File.join(workspace, "old-checkouts"))
    end
    run(tool, root, "install", "--locked")
    run(tool, root, "verify") if scenario == :selected
    raise "locked replay changed files" unless snapshot.call == accepted
  end
end
