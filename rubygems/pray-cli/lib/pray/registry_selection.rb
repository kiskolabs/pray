# frozen_string_literal: true

module Pray
  module Registry
    class NoVersion < Error; end

    module_function

    def select_package_version(metadata, constraint, preferred_version, strict: false)
      if preferred_version
        version = metadata.versions.find { |entry| entry.version == preferred_version }
        if version && Constraint.version_satisfies(version.version, constraint)
          if version.yanked
            message = "package #{metadata.name} #{version.version} is yanked"
            raise Error.resolution(message) if strict

            warn "[pray] warning: #{message}. Keeping the locked version. Run pray update to select another version."
          end
          return version
        end
      end

      selected = nil
      metadata.versions.each do |version|
        next if version.yanked
        next unless Constraint.version_satisfies(version.version, constraint)

        selected = version if selected.nil? || compare_versions(version.version, selected.version).positive?
      end

      raise NoVersion.resolution("no registry version for #{metadata.name} satisfies #{constraint}") unless selected

      selected
    end

    def registry_latest_version_label(metadata)
      highest = metadata.versions.reject { |entry| entry.yanked || Constraint.prerelease?(entry.version) }.max_by { |entry| Gem::Version.new(entry.version) }
      highest&.version
    end

    def compare_versions(left, right)
      Gem::Version.new(left) <=> Gem::Version.new(right)
    end
  end
end
