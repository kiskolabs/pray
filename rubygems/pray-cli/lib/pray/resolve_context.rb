# frozen_string_literal: true

module Pray
  ResolveOptions = Struct.new(
    :offline, :refresh, :unlocked_packages, :refresh_source_revisions,
    :ignore_locked_versions, :environment, :host_packages, :refresh_git_upstreams,
    :update_manifest, :upstream_constraints
  ) do
    def initialize(
      offline: false,
      refresh: false,
      unlocked_packages: Set.new,
      refresh_source_revisions: false,
      ignore_locked_versions: false,
      environment: nil,
      host_packages: {},
      refresh_git_upstreams: false,
      update_manifest: nil,
      upstream_constraints: {}
    )
      super
    end

    def preferred_lock_version(lockfile, package_name)
      return nil unless lockfile
      return nil if ignore_locked_versions || unlocked_packages.include?(package_name)

      lockfile.package.find { |entry| entry.name == package_name }&.version
    end
  end
end
