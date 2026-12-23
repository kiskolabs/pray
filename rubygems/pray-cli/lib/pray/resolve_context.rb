# frozen_string_literal: true

module Pray
  ResolveOptions = Struct.new(
    :offline, :refresh, :unlocked_packages, :refresh_source_revisions,
    :ignore_locked_versions, :environment, :host_packages, :refresh_git_upstreams,
    :update_manifest, :upstream_constraints, :strict, :adopt_git_forks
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
      upstream_constraints: {},
      strict: false,
      adopt_git_forks: false
    )
      super
    end

    def source_refresh(packages, sources, lockfile)
      return false unless refresh || refresh_source_revisions
      return true if unlocked_packages.empty?

      packages.filter_map do |entry|
        next unless unlocked_packages.include?(entry.name)
        next if entry.tarball

        if entry.path
          lockfile&.package&.find { |package| package.name == entry.name }&.upstream&.source
        else
          ResolveSource.implied_source_name(entry, sources)
        end
      end.to_set
    end

    def preferred_lock_version(lockfile, package_name)
      return nil unless lockfile
      return nil if ignore_locked_versions || unlocked_packages.include?(package_name)

      lockfile.package.find { |entry| entry.name == package_name }&.version
    end
  end
end
