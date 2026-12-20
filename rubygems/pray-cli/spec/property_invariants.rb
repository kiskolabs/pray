# frozen_string_literal: true

require_relative "property_support"
require "fileutils"
require "tmpdir"
require "pray-cli"

generators = Polyrun::Property

def write_property_project(root)
  package_root = File.join(root, "packages/base")
  FileUtils.mkdir_p(File.join(package_root, "exports"))
  File.write(File.join(package_root, "base.prayspec"), <<~SPEC)
    Package::Specification.new do |spec|
      spec.name = "sample/base"
      spec.version = "1.0.0"
      spec.files = ["exports/note.md"]
      spec.exports = { "note" => { type: "fragment", path: "exports/note.md" } }
    end
  SPEC
  File.write(File.join(package_root, "exports/note.md"), "property note\n")
  File.write(File.join(root, "Prayfile"), <<~PRAYFILE)
    prayfile "1"
    compose "OUT.md" do
      pray "sample/base", path: "packages/base"
    end
  PRAYFILE
end

def with_property_project(root)
  previous = Pray::Invocation.context
  Pray::Invocation.context = Pray::ProjectInvocationContext.new(root, File.join(root, "Prayfile"), nil)
  yield
ensure
  Pray::Invocation.context = previous
end

def property_projection(root)
  lock_path = File.join(root, "Prayfile.lock")
  dest_path = File.join(root, "OUT.md")
  {
    "installed" => File.file?(lock_path) && File.file?(dest_path),
    "lock" => File.file?(lock_path) ? File.read(lock_path) : "",
    "dest" => File.file?(dest_path) ? File.read(dest_path) : ""
  }
end

generators.machine(:install_lock,
  initial: -> { {"installed" => false, "lock" => "", "dest" => ""} },
  subject: lambda {
    root = Dir.mktmpdir("pray-property-")
    write_property_project(root)
    root
  },
  observe: ->(root) { property_projection(root) },
  cleanup: lambda { |root|
    FileUtils.rm_rf(root)
    true
  }) do |machine|
  machine.command(:install, args: generators.constant(nil),
    predict: ->(_model, _) { [{"installed" => true, "lock" => "*", "dest" => "*"}, :ok] },
    apply: lambda { |root, _|
      with_property_project(root) { Pray.materialize_project(manifest_path: File.join(root, "Prayfile")) }
      :ok
    })
  machine.command(:reinstall, args: generators.constant(nil), guard: ->(model) { model["installed"] },
    predict: ->(model, _) { [model, :ok] },
    apply: lambda { |root, _|
      before = property_projection(root)
      with_property_project(root) { Pray.materialize_project(manifest_path: File.join(root, "Prayfile")) }
      (property_projection(root) == before) ? :ok : :changed
    })
  machine.command(:verify, args: generators.constant(nil), guard: ->(model) { model["installed"] },
    predict: ->(model, _) { [model, :ok] },
    apply: lambda { |root, _|
      with_property_project(root) do
        project = Pray.resolve_project(File.join(root, "Prayfile"))
        Pray.verify_project(project, Pray.read_lockfile(File.join(root, "Prayfile.lock")), strict: true)
      end
      :ok
    })
  machine.command(:verify_before_lock, args: generators.constant(nil), reject: true,
    guard: ->(model) { !model["installed"] },
    predict: ->(model, _) { [model, :denied] },
    apply: lambda { |root, _|
      begin
        with_property_project(root) do
          Pray.read_lockfile(File.join(root, "Prayfile.lock"))
        end
        :denied
      rescue Pray::Error, Errno::ENOENT
        :denied
      end
    })
  machine.invariant(:installed_matches_files) do |model, seen|
    model["installed"] == seen["installed"]
  end
  machine.invariant(:installed_bytes_hold) do |model, seen|
    !model["installed"] || (seen["lock"].include?("manifest_hash") && seen["dest"].include?("<!-- pray:"))
  end
end
