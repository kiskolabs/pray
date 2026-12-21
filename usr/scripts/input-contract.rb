# frozen_string_literal: true

def input_contract(tool)
  fixture("inputs") do |root, lock, dest|
    manifest = File.join(root, "Prayfile")
    original = File.read(manifest)
    package = File.join(root, "packages/base/base.prayspec")
    schema = File.read(package)
    body = File.join(root, "packages/base/note.txt")
    source = File.read(body)
    canonical = JSON.parse(File.read("testdata/shared/inputs/manifest.json"))
    raise "canonical binds" unless JSON.parse(run(tool, root, "manifest")) == canonical

    plan = run(tool, root, "plan")
    raise "input origins" unless plan.include?("level (default)") && plan.include?("name (export)")
    run(tool, root, "format")
    formatted = JSON.parse(run(tool, root, "manifest"))
    %w[symbols symbols_policy prayer_binds export_binds].each do |key|
      raise "format lost #{key}" unless formatted[key] == canonical[key]
    end
    File.write(manifest, original)
    %w[legacy declared strict].each do |policy|
      project = original.sub(":declared", ":#{policy}")
      ['enabled "true"', 'items ["1"]', 'count "01"', 'name 1'].each do |bind|
        key = bind.split.first
        File.write(manifest, project.sub('name "winner"', bind))
        run(tool, root, "install", "--offline", success: false, exit_code: 5) do |error|
          raise "missing key #{key}" unless error.include?(key)
        end
      end
      File.write(manifest, project)
      File.write(package, schema.sub('default: "OK"', 'default: "wrong"'))
      run(tool, root, "package", success: false, exit_code: 5)
      File.write(package, schema)
    end
    File.write(manifest, original)
    File.write(body, source.sub("((pray:name))", "plain"))
    run(tool, root, "package", success: false, exit_code: 5)
    run(tool, root, "publish", "--root", File.join(root, "distribution"), "--dry-run", success: false, exit_code: 5)
    File.write(body, "((pray:count")
    run(tool, root, "package", success: false, exit_code: 5) do |error|
      raise "missing placeholder context" unless error.include?("sample/base") && error.include?("note")
    end
    File.write(body, source)
    File.write(package, schema.sub(', default: "low"', ""))
    run(tool, root, "plan", success: false, exit_code: 5)
    run(tool, root, "outdated", success: false, exit_code: 5)
    File.write(package, schema)
    File.write(manifest, original.sub('name "winner"', 'name "((pray:count))\nsecond"'))
    run(tool, root, "install", "--offline")
    raise "recursive substitution" unless File.read(dest).start_with?("((pray:count))\nsecond")
    before = [File.binread(lock), File.binread(dest)]
    File.write(manifest, original)
    run(tool, root, "render", "--check", success: false, exit_code: 5)
    run(tool, root, "install", "--frozen", success: false, exit_code: 5)
    run(tool, root, "verify", success: false, exit_code: 6)
    raise "mutated frozen state" unless before == [File.binread(lock), File.binread(dest)]
    run(tool, root, "remove", "sample/base")
    raise "remove left package" unless JSON.parse(run(tool, root, "manifest")).fetch("packages").empty?
  end
  local_inputs(tool)
end

def local_inputs(tool)
  fixture("compose-fragment") do |root, _, dest|
    path = File.join(root, "local.md")
    File.write(path, "((pray:user.email))")
    manifest = File.join(root, "Prayfile")
    text = <<~PRAY
      prayfile "1"
      pray do
        user.email "common"
      end
      compose "INSTRUCTIONS.md" do
        pray "./local.md" do
          user.email "local"
        end
      end
      compose "SECOND.md" do
        pray "./local.md"
      end
    PRAY
    File.write(manifest, text)
    plan = run(tool, root, "plan")
    raise "local origins" unless plan.include?("user.email (local)") && plan.include?("user.email (project)")
    run(tool, root, "format")
    run(tool, root, "install")
    raise "local scope" unless File.read(dest).lines.include?("local\n")
    raise "project scope" unless File.read(File.join(root, "SECOND.md")).lines.include?("common\n")
    raise "source mutated" unless File.read(path) == "((pray:user.email))"
    File.write(manifest, text.sub('user.email "local"', 'user.email false'))
    run(tool, root, "plan", success: false, exit_code: 2)
    File.write(manifest, text + "symbols policy: :strict\n")
    run(tool, root, "plan", success: false, exit_code: 5)
  end
end

def input_removal(tool)
  fixture("inputs") do |root, _, _|
    path = File.join(root, "Prayfile")
    original = File.read(path)
    ['pray "sample/base",', 'pray("sample/base", path: "packages/base", file: "INSTRUCTIONS.md") do'].each do |header|
      declaration = original.sub(/^pray "sample\/base",.*$/) { |line| header.end_with?(",") ? line : header }
      File.write(path, declaration.rstrip + " # close\n" + <<~PRAY)
        pray "sample/other", path: "packages/other", file: "other.txt"
      PRAY
      FileUtils.cp_r(File.join(root, "packages/base"), File.join(root, "packages/other")) unless File.directory?(File.join(root, "packages/other"))
      spec = File.join(root, "packages/other/base.prayspec")
      File.write(File.join(root, "packages/other/note.txt"), "constant\n")
      File.write(spec, <<~SPEC)
        Package::Specification.new do |spec|
          spec.name = "sample/other"
          spec.version = "1.0.0"
          spec.files = ["note.txt"]
          spec.exports = { "note" => { type: "file", path: "note.txt" } }
        end
      SPEC
      run(tool, root, "remove", "sample/base")
      names = JSON.parse(run(tool, root, "manifest")).fetch("packages").map { |p| p.fetch("name") }
      raise "removed unrelated declaration or retained removed block" unless names == ["sample/other"]
    end
  end
end

def input_selection(tool)
  fixture("inputs") do |root, _, _|
    original = File.read(File.join(root, "Prayfile"))
    path = File.join(root, "Prayfile")
    run(tool, root, "install", "--locked", success: false, exit_code: 6)
    File.write(path, original.sub(":declared", ":strict").sub("enabled false", "unknown 3\n  enabled false"))
    run(tool, root, "plan", success: false, exit_code: 5)
    file = File.join(root, "packages/base/base.prayspec")
    schema = File.read(file)
    File.write(file, schema.sub('"Int"', '"Unknown"'))
    run(tool, root, "package", success: false, exit_code: 2)
    File.write(file, schema)
    entry = %(pray "sample/base", path: "packages/base" do\n tags ["a", "b"]\nend\n)
    File.write(path, original + entry)
    run(tool, root, "plan")
    File.write(path, original)
    File.write(file, schema.sub('spec.exports = {', 'spec.exports = {
      "other" => { type: "file", path: "note.txt", inputs: ["name", "enabled", "count", "tags", "items", "level", "code", "empty", "none"] },'))
    run(tool, root, "format")
    run(tool, root, "plan")
    File.write(path, original + entry.sub('"a"', '"c"'))
    run(tool, root, "manifest", success: false, exit_code: 2)
  end
end
