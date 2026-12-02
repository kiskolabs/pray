# frozen_string_literal: true

module Pray
  class HostSourceSet
    def initialize(project_root, options)
      @project_root = project_root
      @options = options
      @cargo_packages = SourceRootLocator::CargoPackages.new
      @locations = {}
      @prayers_roots = {}
      @versions = {}
    end

    def package_root(source, package_name)
      directory = LocalPrayer.path_source_package_directory(source.name, package_name)
      if directory == "." || !SourceRootLocator.host_relative_path?(directory)
        raise Error.resolution("invalid host prayer package name")
      end

      subdir = source.subdir || SourceRootLocator::DEFAULT_HOST_PRAYERS_SUBDIR
      artifact = "host:#{source.kind}:#{source.url}/#{subdir}/#{directory}"
      [SourcePath.declared_directory(prayers_root(source), directory, "package directory"), nil, artifact]
    end

    def versions
      @versions.dup
    end

    private

    def prayers_root(source)
      @prayers_roots[source.name] ||= begin
        key = [source.kind, source.url]
        location = @locations[key] ||= SourceRootLocator.locate_host_package(@project_root, *key, @options, @cargo_packages)
        root = SourceRootLocator.host_prayers_directory(location, *key, source.subdir)
        @versions[source.name] = location.version if location.version
        root
      end
    end
  end
end
