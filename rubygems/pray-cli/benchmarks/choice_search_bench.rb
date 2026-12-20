# frozen_string_literal: true

ENV["BUNDLE_GEMFILE"] = File.expand_path("../Gemfile", __dir__)
require "bundler/setup"
require "digest"
require "json"
require_relative "../lib/pray"

PARENTS = %w[a b e f].freeze
CHILDREN = %w[c d].freeze
VERSIONS = %w[1.0.0 2.0.0].freeze
ROOTS = PARENTS.map { |name| Pray::ManifestPackage.new(name: name, source: "dist") }
CATALOG = (PARENTS + CHILDREN).to_h do |name|
  releases = VERSIONS.map { |version| Pray::RegistryPackageVersion.new(version: version) }
  [name, Pray::RegistryPackageMetadata.new(name: name, versions: releases)]
end

def catalog(random)
  PARENTS.to_h do |name|
    # Level zero omits an edge. One release per parent permits C 1 and D 1.
    levels = [Array.new(2) { random.rand(2) }, Array.new(2) { random.rand(3) }]
    [name, VERSIONS.zip(levels.shuffle(random: random)).to_h]
  end
end

def solve(options, interrupt: nil)
  calls = 0
  packages = Pray::ResolveDeps.resolve_required(ROOTS, {}) do |entry|
    calls += 1
    raise "lookup budget exceeded" if calls > 88
    raise Pray::Error.integrity("fixture mismatch") if calls == interrupt

    metadata = CATALOG.fetch(entry.name)
    version = Pray::Registry.select_package_version(metadata, entry.constraint, nil).version
    levels = options.dig(entry.name, version) || []
    edges = levels.each_with_index.filter_map do |level, child|
      Pray::PackageDependency.new(CHILDREN[child], VERSIONS[level - 1], false) if level.positive?
    end
    spec = Pray::PackageSpec.new(name: entry.name, version: version, dependencies: edges)
    Pray::ResolvedPackage.new(declaration: entry, spec: spec, registry_latest_version: VERSIONS.last)
  end
  [calls, verify_solution(options, packages)]
end

def verify_interruptions(options, calls, expected)
  1.upto(calls) do |position|
    solve(options, interrupt: position)
    raise "accepted an integrity error at lookup #{position}"
  rescue Pray::Error
    next
  end
  raise "failed lookup changed a later search" unless solve(options) == [calls, expected]
end

def verify_solution(options, packages)
  actual = packages.to_h { |package| [package.spec.name, package.spec.version] }
  raise "wrong roots" unless packages.first(ROOTS.size).map(&:declaration) == ROOTS

  needed = PARENTS.dup
  PARENTS.each do |name|
    options.fetch(name).fetch(actual.fetch(name)).each_with_index do |level, child|
      next if level.zero?

      target = CHILDREN[child]
      needed << target
      raise "wrong version for #{target}" unless actual.fetch(target) == VERSIONS.fetch(level - 1)
    end
  end
  raise "wrong closure" unless packages.size == actual.size && actual.keys.sort == needed.uniq.sort

  actual
end

random = Random.new(48)
count = Integer(ENV.fetch("PRAY_CHOICE_CASES", "3000"))
raise ArgumentError, "invalid sample count" unless count.positive?

interruptions = []
digest = Digest::SHA256.new
maximum = 0
start = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
samples = Array.new(count) do |index|
  options = catalog(random)
  before = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  calls, actual = solve(options)
  elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - before
  # These seed positions previously lost viable releases when an edge disappeared.
  interruptions << [options, calls, actual] if [256, 270, 882, 1519].include?(index)
  maximum = [maximum, calls].max
  digest << JSON.generate(actual.sort)
  elapsed * 1000
rescue => error
  raise "catalog #{index} #{options.inspect} #{error.message}"
end.sort
cpu = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - start
interruptions.each { |args| verify_interruptions(*args) }
puts JSON.generate(cases: count, maximum: maximum, interruptions: interruptions.sum { |args| args[1] },
  cpu_ms_per_case: cpu * 1000 / count,
  p95_ms: samples[(count * 0.95).ceil - 1], output_sha256: digest.hexdigest)
