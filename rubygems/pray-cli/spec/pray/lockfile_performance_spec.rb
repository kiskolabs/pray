# frozen_string_literal: true

require "spec_helper"

RSpec.describe "lockfile resource budgets" do
  def destination_ledger
    header = <<~TOML
      prayfile_lock = "1"
      spec = "0.1"
      generated_by = "pray test"
      manifest_hash = "sha256:#{"b" * 64}"
      source = []
      package = []
      target = []
      managed_span = []
    TOML
    header + (0...1000).map do |index|
      <<~TOML
        [[provisioned]]
        path = "out/#{index}"
        content_hash = "sha256:#{"a" * 64}"
        package = "sample/files"
        export = "files"
      TOML
    end.join
  end

  it "loads a thousand destinations within a bounded allocation budget" do
    text = destination_ledger
    allocated = GC.stat(:total_allocated_objects)
    lockfile = Pray.parse_lockfile(text)
    used = GC.stat(:total_allocated_objects) - allocated

    expect(lockfile.provisioned.size).to eq(1000)
    expect(lockfile.provisioned.last.path).to eq("out/999")
    expect(used).to be < 60_000
  end

  it "plans from a large previous lock within one parsing allocation budget" do
    original_context = Pray::Invocation.context
    Dir.mktmpdir("pray-large-plan-") do |root|
      File.write(File.join(root, "Prayfile"), "prayfile \"1\"\n")
      File.write(File.join(root, "Prayfile.lock"), destination_ledger)
      allocated = GC.stat(:total_allocated_objects)
      expect { Pray::CLI.run(["--path", root, "plan"]) }.to output(/Lockfile: update/).to_stdout
      used = GC.stat(:total_allocated_objects) - allocated

      expect(used).to be < 60_000
    end
  ensure
    Pray::Invocation.context = original_context
  end

  it "collects normalized tree destinations within a bounded allocation budget" do
    Dir.mktmpdir("pray-large-tree-") do |root|
      names = (0...1000).map { |index| "./#{index}.txt" }
      names.each { |name| File.write(File.join(root, name), "content") }
      project = Pray::ResolvedProject.new(project_root: root)
      package = Pray::ResolvedPackage.new(declaration: Pray::ManifestPackage.new(name: "sample/files"))
      destinations = []
      allocated = GC.stat(:total_allocated_objects)
      Pray::Render.collect_tree_files(project, root, File.join(root, "out/./nested"), names,
        [], [], package, "files", destinations)
      used = GC.stat(:total_allocated_objects) - allocated

      expect(destinations.size).to eq(1000)
      expect(destinations.last.path).to eq("out/nested/999.txt")
      expect(used).to be < 100_000
    end
  end

  context "when building path package locks" do
    it "keeps package and artifact paths relative within the allocation budget" do
      root = "/workspace/project"
      packages = Array.new(100) do |index|
        path = "#{root}/packages/#{index}"
        Pray::ResolvedPackage.new(
          declaration: Pray::ManifestPackage.new(name: "sample/#{index}"),
          root: path, spec: Pray::PackageSpec.new(version: "1.0.0"),
          artifact: "path:#{path}", tree_hash: "sha256:tree", artifact_hash: "sha256:artifact", selected_exports: ["a"]
        )
      end
      before = GC.stat(:total_allocated_objects)
      lock = Pray.build_lockfile("sha256:manifest", nil, root, [], [], [], packages, {}, {})
      text = Pray.serialize_lockfile(lock)
      allocated = GC.stat(:total_allocated_objects) - before

      restored = Pray.parse_lockfile(text)
      expect(restored.package.size).to eq(packages.size)
      restored.package.each do |entry|
        expect(entry.path).to eq("./packages/#{entry.name.split("/").last}")
        expect(entry.artifact).to eq("path:#{entry.path}")
      end
      expect(allocated).to be < 15_000
    end

    it "matches lexical relative paths for combinations of separators and dot segments" do
      ["/", "/work", "/work/./pkg"].each do |root|
        ["", ".", "..", "pkg", "ä"].repeated_permutation(3) do |parts|
          path = parts.join("/")
          relative = Pathname(root).join(path).relative_path_from(Pathname(root)).to_s
          expected = (relative == ".") ? relative : "./#{relative}"
          expect(Pray::LockfileIO.relative_lockfile_path(root, path)).to eq(expected)
        end
      end
    end

    it "normalizes dot segments without confusing sibling roots or absolute artifacts" do
      root = "/projects/work"
      {
        "/projects/work" => ".",
        "/projects/workshop/pkg" => "./../workshop/pkg",
        "/projects/work/./lib/../ä" => "./ä",
        "/projects/work/../work/pkg/" => "./pkg",
        "pkg//notes" => "./pkg/notes",
        "../shared" => "./../shared"
      }.each do |path, expected|
        expect(Pray::LockfileIO.relative_lockfile_path(root, path)).to eq(expected)
      end
      expect(Pray::LockfileIO.normalize_lockfile_artifact(root, "path:/projects/work/other", "pkg")).to eq("path:./other")
    end
  end
end
