# frozen_string_literal: true

require "json"
require_relative "../../../rubygems/pray-cli/lib/pray"

input = JSON.parse($stdin.read)
ranges = input.fetch("ranges").map { |version, constraint| Pray::Constraint.version_satisfies(version, constraint) }
catalogs = input.fetch("catalogs").map do |rows, constraint, pin|
  versions = rows.map { |version, yanked| Pray::RegistryPackageVersion.new(version:, yanked:) }
  metadata = Pray::RegistryPackageMetadata.new(name: "sample/base", versions:)
  Pray::Registry.select_package_version(metadata, constraint, pin).version
rescue Pray::Registry::NoVersion
  nil
end
packages = input.fetch("packages").map do |path|
  entries = Pray.resolve_project(path).packages
  raise "expected one package" unless entries.size == 1

  [false, true].product(%i[standard metadata strict]).map do |publish, mode|
    Pray::PackageLicense.check!(entries.first, mode, publish:)
    true
  rescue Pray::Error => error
    raise unless error.category == :manifest

    false
  end
end
puts JSON.generate({ranges:, catalogs:, packages:})
