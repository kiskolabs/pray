# frozen_string_literal: true

require "digest"
require "json"
require_relative "../lib/pray"

raise ArgumentError, "expected --prior-pin or no arguments" unless ARGV.empty? || ARGV == ["--prior-pin"]

PRIOR = ARGV.empty? ? nil : "1.0.0"
REQUIRED_PARENT = PRIOR ? "1.1.0" : "1.0.0"
WARMUP = Integer(ENV.fetch("PRAY_BENCH_WARMUP", "5"))
ITERATIONS = Integer(ENV.fetch("PRAY_BENCH_ITERATIONS", "50"))
raise ArgumentError, "invalid sample count" if WARMUP.negative? || !ITERATIONS.positive?

def resolve_shared(roots, catalog)
  calls = 0
  expected_calls = 3 * (roots.length - 1) + 2
  packages = Pray::ResolveDeps.resolve_required(roots, {}) do |declaration|
    calls += 1
    raise "lookup budget exceeded" if calls > expected_calls

    metadata = catalog.fetch(declaration.name)
    version = Pray::Registry.select_package_version(metadata, declaration.constraint, PRIOR).version
    spec = Pray::PackageSpec.new(name: declaration.name, version: version)
    unless declaration.name == "sample/common"
      rule = (version == REQUIRED_PARENT) ? "1.0.0" : "2.0.0"
      spec.dependencies << Pray::PackageDependency.new("sample/common", rule, false)
    end
    Pray::ResolvedPackage.new(declaration: declaration, spec: spec, registry_latest_version: metadata.versions.last.version)
  end
  raise "unexpected lookup count #{calls}" unless calls == expected_calls
  raise "unexpected declarations" unless packages.map(&:declaration) == roots
  raise "incorrect shared release" unless packages.last.spec.version == "1.0.0"
  raise "incorrect parent" unless packages[0...-1].all? { |package| package.spec.version == REQUIRED_PARENT }

  packages
end

def benchmark_parents(count)
  roots = Array.new(count) { |index| Pray::ManifestPackage.new(name: "sample/p#{index}", source: "dist") }
  roots << Pray::ManifestPackage.new(name: "sample/common", source: "dist", constraint: "1.0.0")
  versions = %w[1.0.0 1.1.0 1.5.0].map { |version| Pray::RegistryPackageVersion.new(version: version) }
  catalog = roots.to_h { |entry| [entry.name, Pray::RegistryPackageMetadata.new(name: entry.name, versions: versions)] }
  WARMUP.times { resolve_shared(roots, catalog) }
  selected = nil
  samples = Array.new(ITERATIONS) do
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
    selected = resolve_shared(roots, catalog)
    (Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) - start) / 1000.0
  end.sort
  result = selected.map { |package| [package.declaration.name, package.declaration.constraint, package.spec.version] }
  puts JSON.generate(prior: PRIOR, parents: count, calls: 3 * count + 2, iterations: ITERATIONS, warmup: WARMUP,
    p50_us: samples[ITERATIONS / 2], p95_us: samples[(ITERATIONS * 0.95).ceil - 1],
    output_sha256: Digest::SHA256.hexdigest(JSON.generate(result)))
end

[1, 10, 100].each { |count| benchmark_parents(count) }
