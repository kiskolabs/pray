# frozen_string_literal: true

module Pray
  module LockfileCache
    # A Git catalog revision changes the cache suffix even for identical releases.
    def self.retain_locations(lockfile, previous)
      return unless previous

      prior = previous.package.to_h { |entry| [entry.name, entry] }
      catalogs = pinned_catalogs(lockfile, previous)
      lockfile.package.map! do |entry|
        old = prior[entry.name]
        next entry unless old && old.path != entry.path && old.path.start_with?("./.pray/cache/registry/")
        source = entry.source || (lockfile.source.one? ? lockfile.source.first.name : entry.name.split("/").first)
        next entry unless catalogs.include?(source)
        next entry unless old.path.match?(%r{/[a-f0-9]{16}\z}) && File.dirname(old.path) == File.dirname(entry.path)
        next entry unless old.artifact == "path:#{old.path}" && entry.artifact == "path:#{entry.path}"

        candidate = entry.dup
        candidate.path = old.path
        candidate.artifact = old.artifact
        (candidate == old) ? old : entry
      end
    end

    def self.pinned_catalogs(lockfile, previous)
      sources = previous.source.to_h { |source| [source.name, source] }
      lockfile.source.filter_map do |source|
        before = sources[source.name]
        source.name if source.kind == "git" && source.revision && before&.kind == source.kind && before.url == source.url
      end.to_set
    end
  end
end
