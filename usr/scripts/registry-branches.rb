# frozen_string_literal: true

module RegistryBranches
  CATALOG = {
    "c" => {"1.0.0" => {}, "2.0.0" => {}},
    "d" => {"1.0.0" => {}, "2.0.0" => {}},
    "e" => {"1.0.0" => {"d" => "1.0.0"}},
    "x" => {"1.0.0" => {}},
    "a" => {"1.0.0" => {"c" => "1.0.0", "d" => "2.0.0", "x" => "*"}, "1.1.0" => {"c" => "2.0.0"}},
    "b" => {"1.0.0" => {"c" => "2.0.0"}, "1.1.0" => {"c" => "1.0.0"}},
    "h" => {
      "1.0.0" => {"c" => "1.0.0"}, "1.1.0" => {"c" => "2.0.0"}, "1.5.0" => {"c" => "1.0.0"}
    }
  }.freeze

  def self.cases
    cases = {"d" => "1.0.0", "e" => "1.0.0", "h" => "1.1.0"}.flat_map do |anchor, version|
      ["a", "b", anchor].permutation.map do |names|
        [nil, names.to_h { |name| [name, (name == anchor) ? version : "*"] }, 1]
      end
    end
    cases << [{"b" => "1.1.0"}, {"a" => "*", "b" => "*", "h" => "1.1.0"}, 1]
    cases << [nil, {"a" => "1.1.0", "b" => "1.1.0", "h" => "*"}, 0]
    locked = {"h" => "1.0.0"}
    %w[h c].permutation.each do |names|
      roots = names.to_h { |name| [name, (name == "h") ? "~> 1.0" : "2.0.0"] }
      cases << [locked, roots, 1]
      cases << [locked, roots.merge("h" => "1.0.0"), 0]
    end
    cases << [locked, {"h" => "*", "c" => "1.0.0"}, 2]
    cases << [{"a" => "1.1.0"}, {"a" => "*", "b" => "1.1.0", "d" => "1.0.0"}, 0]
  end
end

def branch_checks(tool)
  failures = []
  four_parent_checks(tool, failures)
  catalog = RegistryBranches::CATALOG
  Dir.mktmpdir do |source|
    RegistryModel.build(source, catalog: catalog)
    Dir.mktmpdir do |root|
      FileUtils.cp_r(File.join(source, "distribution"), root)
      check_install(tool, root, {"h" => "1.0.0"}, {"h" => "1.0.0", "c" => "1.0.0"})
      run(:rust, root, "yank", "sample/h", "1.1.0", "--root", File.join(root, "distribution"))
      check_install(tool, root, {"h" => "*", "c" => "2.0.0"}, nil)
    end
    independent_branches(tool, source)
    RegistryBranches.cases.each do |initial, roots, count|
      choices = RegistryModel.solutions(roots, catalog: catalog)
      raise "expected #{count} assignments, found #{choices.size}" unless choices.size == count

      Dir.mktmpdir do |root|
        FileUtils.cp_r(File.join(source, "distribution"), root)
        if initial
          prior = RegistryModel.solutions(initial, catalog: catalog).fetch(0)
          check_install(tool, root, initial, prior)
        end
        expected = choices.one? ? choices.first : choices.find { |choice| initial && initial <= choice }
        raise "no compatible locked choice" if count.positive? && !expected

        check_install(tool, root, roots, expected, lock_change: initial && count == 1)
      end
    rescue RuntimeError => error
      failures << "#{roots.inspect} #{error.message}"
    end
  end
  raise failures.join("\n") unless failures.empty?
end

# Mask 4422 in the four-parent model. Only the pair C 2, D 1 is common.
def four_parent_checks(tool, failures)
  pair = ->(c, d) { {"c" => "#{c}.0.0", "d" => "#{d}.0.0"} }
  catalog = RegistryBranches::CATALOG.slice("c", "d").merge(
    "a" => {"1.0.0" => pair.call(1, 2), "2.0.0" => pair.call(2, 1)},
    "b" => {"1.0.0" => pair.call(1, 1), "2.0.0" => pair.call(2, 1)},
    "e" => {"1.0.0" => pair.call(2, 1), "2.0.0" => pair.call(1, 1)},
    "f" => {"1.0.0" => pair.call(2, 1), "2.0.0" => pair.call(1, 1)}
  )
  roots = %w[a b e f].to_h { |name| [name, "*"] }
  check_parent_catalog(tool, failures, catalog, roots, true)
  # A release can drop one edge. The two exact dependencies need not occur together.
  mixed = catalog.slice("c", "d").merge(
    "a" => {"1.0.0" => {"d" => "1.0.0"}, "2.0.0" => {"d" => "2.0.0"}},
    "b" => {"1.0.0" => {"d" => "2.0.0"}, "2.0.0" => {"c" => "1.0.0"}},
    "e" => {"1.0.0" => pair.call(1, 1), "2.0.0" => pair.call(2, 1)},
    "f" => {"1.0.0" => pair.call(1, 1), "2.0.0" => pair.call(1, 2)}
  )
  check_parent_catalog(tool, failures, mixed, roots, false)
end

def check_parent_catalog(tool, failures, catalog, roots, replay)
  choices = RegistryModel.solutions(roots, catalog: catalog)
  raise "ambiguous four-parent graph" unless choices.one?

  Dir.mktmpdir do |source|
    RegistryModel.build(source, catalog: catalog)
    orders = replay ? [roots, roots.to_a.reverse.to_h] : [roots]
    orders.each_with_index do |order, index|
      Dir.mktmpdir do |root|
        FileUtils.cp_r(File.join(source, "distribution"), root)
        if index.positive?
          prior = {"e" => "2.0.0", "f" => "2.0.0"}
          check_install(tool, root, prior, RegistryModel.solutions(prior, catalog: catalog).fetch(0))
        end
        check_install(tool, root, order, choices.first, lock_change: index.positive?)
      end
    rescue RuntimeError => error
      failures << "#{order.inspect} #{error.message}"
    end
  end
end

# Independent projects must retain their solutions when installed together.
def independent_branches(tool, source)
  roots = {}
  expected = {}
  2.times do |index|
    suffix = ->(name) { "#{name}#{index}" }
    catalog = RegistryBranches::CATALOG.except("h").transform_keys(&suffix).transform_values do |versions|
      versions.transform_values { |edges| edges.transform_keys(&suffix) }
    end
    group = {"a" => "*", "b" => "*", "e" => "1.0.0"}.transform_keys(&suffix)
    assignments = RegistryModel.solutions(group, catalog: catalog)
    raise "ambiguous branch" unless assignments.one?

    RegistryModel.build(source, catalog: catalog)
    roots.merge!(group)
    expected.merge!(assignments.first)
  end
  Dir.mktmpdir do |root|
    FileUtils.cp_r(File.join(source, "distribution"), root)
    check_install(tool, root, roots, expected)
  end
end
