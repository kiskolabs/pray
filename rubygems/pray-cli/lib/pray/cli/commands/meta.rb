# frozen_string_literal: true

module Pray
  module CLI
    def version_command
      puts "pray #{Pray::VERSION}"
    end

    def vendor_command
      project = resolve_current_project
      project.packages.each do |package|
        spec = package.spec
        destination = Registry.vendor_directory(project.project_root, spec.name, spec.version)
        next if destination == package.root

        parent = File.dirname(destination)
        FileUtils.mkdir_p(parent)
        Dir.mktmpdir(".vendor-", parent) do |staging|
          candidate = File.join(staging, "package")
          FileUtils.mkdir(candidate)
          Archive.unpack_praypkg(Archive.build_package_archive_bytes(package), candidate)
          previous = File.join(staging, "previous")
          File.rename(destination, previous) if File.exist?(destination)
          begin
            File.rename(candidate, destination)
          rescue SystemCallError
            File.rename(previous, destination) if File.exist?(previous)
            raise
          end
        end
      end
    end

    def clean_command(unused: false)
      project_root = Invocation.project_root
      if unused
        CacheClean.clean_unused_registry_cache(project_root)
        return
      end
      remove_path_if_exists(File.join(project_root, ".pray/cache"))
      remove_path_if_exists(File.join(project_root, ".pray/vendor"))
      remove_path_if_exists(File.join(project_root, ".pray/state.json"))
    end
  end
end
