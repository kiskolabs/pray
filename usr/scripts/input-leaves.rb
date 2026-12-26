# frozen_string_literal: true

def input_leaves(tool)
  fixture("inputs") do |root, _, _|
    folder = File.join(root, "packages/base/docs")
    FileUtils.mkdir_p(folder)
    File.write(File.join(folder, "used"), "((pray:contact)) ((pray:link))")
    File.write(File.join(folder, "unused"), "((pray:omitted))")
    File.binwrite(File.join(folder, "raw"), "\xff((pray:omitted))".b)
    spec = File.join(root, "packages/base/base.prayspec")
    File.write(spec, <<~SPEC)
      Package::Specification.new do |spec|
        spec.name = "sample/base"
        spec.version = "1.0.0"
        spec.files = ["docs/used", "docs/unused", "docs/raw"]
        spec.inputs = {
          "contact" => { type: "Email", required: true },
          "link" => { type: "Url", default: "https://demo.7c3e9a1b" },
          "omitted" => { required: true }
        }
        spec.exports = {
          "docs" => { type: "folder", path: "docs", except: ["unused"], inputs: ["contact", "link"] }
        }
      end
    SPEC
    path = File.join(root, "Prayfile")
    File.write(path, <<~PRAY)
      prayfile "1"
      symbols policy: :strict
      tree "out" do
        pray "sample/base", path: "packages/base" do
          contact "user@demo.7c3e9a1b"
        end
      end
    PRAY
    run(tool, root, "install")
    used = File.join(root, "out/docs/used")
    raise "builtins" unless File.read(used) == "user@demo.7c3e9a1b https://demo.7c3e9a1b"
    raise "binary" unless File.binread(File.join(root, "out/docs/raw")) == File.binread(File.join(folder, "raw"))
    raise "excluded leaf" if File.exist?(File.join(root, "out/docs/unused"))
    run(tool, root, "verify")
    File.write(File.join(folder, "extra"), "((pray:omitted)) ((pray:fallback))")
    File.write(spec, File.read(spec).sub('"docs/raw"', '"docs/raw", "docs/extra"')
      .sub('"omitted" =>', '"fallback" => { default: "x" }, "omitted" =>')
      .sub('["contact", "link"]', '["contact", "link", "omitted", "fallback"]'))
    filtered = File.read(path).sub('path: "packages/base"', 'path: "packages/base", only: ["used", "raw"]')
    File.write(path, filtered)
    run(tool, root, "format")
    plan = run(tool, root, "plan")
    raise "unused default reported" if plan.include?("fallback (default)")
    run(tool, root, "install")
    TOOLS.each_key { |reader| run(reader, root, "install", "--frozen", "--offline") }
    raise "consumer exclusion" if File.exist?(File.join(root, "out/docs/extra"))
    File.write(path, filtered.sub('only: ["used", "raw"]', 'except: ["extra"]'))
    run(tool, root, "install")
    TOOLS.each_key { |reader| run(reader, root, "install", "--frozen", "--offline") }
    File.write(path, filtered.sub('only: ["used", "raw"]', 'only: [1]'))
    run(tool, root, "manifest", success: false, exit_code: 2)
    File.write(path, filtered.sub("user@", ""))
    run(tool, root, "plan", success: false, exit_code: 5)
  end
  legacy_inputs(tool)
end

def legacy_inputs(tool)
  fixture("compose-fragment") do |root, _, dest|
    path = File.join(root, "Prayfile")
    body = File.join(root, "packages/base/exports/note.md")
    File.write(body, "((pray:value))\n")
    FileUtils.cp_r(File.join(root, "packages/base"), File.join(root, "packages/prod"))
    schema = File.join(root, "packages/prod/base.prayspec")
    File.write(schema, File.read(schema).sub("sample/base", "sample/prod"))
    File.write(File.join(root, "packages/prod/exports/note.md"), "plain")
    text = <<~PRAY
      prayfile "1"
      target :tool_a do
        output "INSTRUCTIONS.md"
        max_bytes 512
      end
      group :production do
        pray "sample/prod", path: "packages/prod"
      end
      group :development do
        pray "sample/base", path: "packages/base"
      end
    PRAY
    File.write(path, text)
    run(tool, root, "--env", "production", "plan")
    run(tool, root, "--env", "development", "plan", success: false, exit_code: 5)
    project = text + %(pray do\n  value "legacy"\nend\n)
    File.write(path, project)
    run(tool, root, "--env", "development", "install")
    raise "legacy" unless File.read(dest).lines.include?("legacy\n")
    File.write(path, project.sub("legacy", "Z" * 512))
    run(tool, root, "--env", "development", "plan", success: false, exit_code: 5)
    File.write(path, project + "symbols policy: :strict\n")
    run(tool, root, "--env", "development", "plan", success: false, exit_code: 5)
  end
end

def input_plan_ids(tool, root)
  path = File.join(root, "Prayfile")
  manifest = File.read(path)
  begin
    ids = [manifest, manifest.sub('name "prayer"', 'name "overridden"')].map do |text|
      File.write(path, text)
      JSON.parse(run(tool, root, "update", "--dry-run", "--json")).fetch("plan_id")
    end
    raise "preview ignored shadowed bind change" if ids.uniq.size != 2
    ids
  ensure
    File.write(path, manifest)
  end
end
