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

        RegistryInstall.replace_directory(destination) do |candidate|
          Archive.unpack_praypkg(Archive.build_package_archive_bytes(package), candidate)
          Registry.record_artifact(candidate, package.artifact_hash)
          Registry.save_snapshot(project, package, candidate)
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
