# frozen_string_literal: true

module Pray
  module SourceRootLocator
    class CargoPackages
      def locate(project_root, name)
        packages = @packages ||= read_packages(project_root)
        return packages[name] if packages[name]
        if packages.key?(name)
          raise Error.resolution("crate package #{name} has multiple entries in the project install tree")
        end

        raise SourceRootLocator.missing_host_package("crate", name)
      end

      private

      def read_packages(project_root)
        stdout, _stderr, status = Open3.capture3(
          "cargo", "metadata", "--format-version", "1", "--frozen", chdir: project_root
        )
        return {} unless status.success?

        metadata = JSON.parse(stdout)
        return {} unless metadata.is_a?(Hash) && metadata["packages"].is_a?(Array)

        metadata["packages"].each_with_object({}) do |entry, packages|
          next unless entry.is_a?(Hash) && entry["name"].is_a?(String)

          manifest = entry["manifest_path"]
          next unless manifest.is_a?(String) && Pathname.new(manifest).absolute?

          name = entry["name"]
          packages[name] = if packages.key?(name)
            nil
          else
            HostPackageLocation.new(
              install_root: File.dirname(manifest),
              version: entry["version"].is_a?(String) ? entry["version"] : nil
            )
          end
        end
      rescue Errno::ENOENT, JSON::ParserError
        {}
      end
    end
  end
end
