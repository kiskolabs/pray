# frozen_string_literal: true

require_relative "release-fixture"

# Dependency sets vary by release. Only the test writer uses the CLI to build archives.
module RegistryModel
  module_function

  RELEASES = {
    "x" => {"1.0.0" => {}}, "y" => {"1.0.0" => {}},
    "c" => {"2.0.0" => {"x" => "*"}, "1.0.0" => {}, "1.5.0" => {"y" => "*"}},
    "a" => {"1.0.0" => {"c" => "1.0.0"}, "1.1.0" => {"c" => ">= 1.0"}},
    "b" => {"1.0.0" => {"c" => "~> 1.0"}},
    "d" => {"1.0.0" => {"c" => "1.0.0"}},
    "e" => {"1.0.0" => {"c" => "~> 2.0"}},
    "f" => {"1.0.0" => {"b" => "*"}},
    "h" => {"1.0.0" => {"c" => "1.0.0"}, "1.1.0" => {"c" => "2.0.0"}},
    "g" => {"1.0.0" => {"a" => "1.0.0"}}
  }.freeze
  SEARCH = {
    "c" => {"1.0.0" => {}, "2.0.0" => {}},
    "m" => {"1.0.0" => {}, "2.0.0" => {}},
    "x" => {"1.0.0" => {}}, "y" => {"1.0.0" => {"m" => "1.0.0"}},
    "a" => {"1.0.0" => {"c" => "1.0.0", "y" => "*"},
            "1.1.0" => {"c" => "2.0.0", "x" => "*"},
            "1.5.0" => {"c" => "2.0.0", "x" => "*"}},
    "b" => {"1.0.0" => {"c" => "1.0.0"}, "1.1.0" => {"c" => "2.0.0"}},
    "d" => {"1.0.0" => {"m" => "1.0.0"}, "1.1.0" => {"m" => "2.0.0"}},
    "z" => {"1.0.0" => {"a" => "1.0.0"}},
    "g" => {"1.0.0" => {"b" => "1.0.0"}, "1.1.0" => {"b" => "1.1.0"}}
  }.freeze
  ACCEPTED = {
    "*" => %w[1.0.0 1.1.0 1.5.0 2.0.0], ">= 1.0" => %w[1.0.0 1.1.0 1.5.0 2.0.0],
    "~> 1.0" => %w[1.0.0 1.1.0 1.5.0], "~> 2.0" => %w[2.0.0],
    "1.0.0" => %w[1.0.0], "1.1.0" => %w[1.1.0], "2.0.0" => %w[2.0.0]
  }.freeze

  def solutions(roots, yanked: [], catalog: RELEASES)
    domains = catalog.values.map { |versions| [nil, *versions.keys] }
    domains.first.product(*domains.drop(1)).filter_map do |versions|
      assignment = catalog.keys.zip(versions).to_h.compact
      next if yanked.include?(assignment["c"])
      next unless roots.all? { |key, pin| assignment[key] == pin || ACCEPTED.fetch(pin, []).include?(assignment[key]) }

      # In this acyclic catalog every selected non-root must have a selected parent.
      needed = roots.keys.dup
      valid = assignment.all? do |key, version|
        catalog.fetch(key).fetch(version).all? do |target, range|
          needed << target
          ACCEPTED.fetch(range).include?(assignment[target])
        end
      end
      assignment if valid && (assignment.keys - needed).empty?
    end
  end

  def expected(roots, locked: nil, yanked: [])
    valid = solutions(roots, yanked: yanked)
    valid.max_by do |choice|
      [locked && choice["c"] == locked ? 1 : 0, *%w[a h c].map { |key| choice[key].to_s.split(".").map(&:to_i) }]
    end
  end

  def build(root, catalog: RELEASES)
    catalog.each do |name, versions|
      directory = File.join(root, name)
      Dir.mkdir(directory)
      versions.each do |version, edges|
        # Publishing a path package checks its dependencies in the source tree.
        if edges.any?
          requirements = solutions({name => version}, catalog: catalog).fetch(0)
          requirements.except(name).each { |key, release| write_package(root, key, release, catalog) }
        end
        write_package(root, name, version, catalog)
        File.write(File.join(root, "Prayfile"), %(prayfile "1"\npray "sample/#{name}", path: "#{name}"\n))
        run(:rust, root, "publish", "--root", File.join(root, "distribution"))
      end
    end
  end

  def write_package(root, name, version, catalog)
    edges = catalog.fetch(name).fetch(version)
    File.write(File.join(root, name, "note.md"), "#{name} #{version}\n")
    lines = edges.map { |to, rule| %(  spec.add_dependency "sample/#{to}", "#{rule}") }
    File.write(File.join(root, name, "#{name}.prayspec"), <<~SPEC)
      Package::Specification.new do |spec|
        spec.name = "sample/#{name}"
        spec.version = "#{version}"
        spec.files = ["note.md"]
        spec.exports = {"note" => {type: "fragment", path: "note.md"}}
      #{lines.join("\n")}
      end
    SPEC
    ReleaseFixture.add_terms(File.join(root, name, "#{name}.prayspec"))
  end
end
