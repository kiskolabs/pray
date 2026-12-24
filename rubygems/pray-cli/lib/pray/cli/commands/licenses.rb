# frozen_string_literal: true

module Pray
  module CLI
    def display(value)
      value.gsub(/[[:cntrl:]]/, " ")
    end

    def preview_licenses(project)
      return if Terminal.quiet?

      project.packages.each do |package|
        spec = package.spec
        puts display("#{spec.name} license: #{spec.license}") if spec.license
      end
    end

    def license_command
      packages = ensure_existing_lockfile(lockfile_path).package
      puts "No locked packages." if packages.empty?
      packages.each do |entry|
        spec = installed_spec(entry)
        puts display("#{spec.name} #{entry.version}  #{spec.license || "license unspecified"}")
        {
          "Source" => spec.source_code_uri || entry.source || entry.path,
          "Upstream" => spec.upstream_uri, "Upstream license" => spec.upstream_license,
          "Copyright" => spec.copyright, "Modified" => spec.modified
        }.each do |label, text|
          puts display("  #{label}: #{Publish.redact_publish_target(text)}") if text
        end
        spec.files.each do |name|
          puts display("  #{File.join(entry.path, name)}") if PackageLicense.document?(name)
        end
      end
    end

    def installed_spec(entry)
      relative = Pathname(PathSafety.validate_project_relative_path!(entry.path)).cleanpath.to_s
      root = SourcePath.declared_directory(project_root, relative, "locked package")
      name = File.basename(Resolve.find_prayspec_file(root))
      spec = Pray.parse_package_spec(SourcePath.read(root, name, "prayspec").force_encoding("UTF-8"))
      unless spec.name == entry.name && spec.recorded_version == entry.version
        raise Error.integrity("installed package does not match #{entry.name} #{entry.version}")
      end
      if spec.tree_hash_for_root(root) != entry.tree_hash
        raise Error.integrity("#{entry.name} does not match the locked tree hash")
      end
      if relative.start_with?(".pray/cache/registry/", ".pray/vendor/") &&
          !Registry.artifact_matches?(root, entry.artifact_hash)
        raise Error.integrity("#{entry.name} does not match the locked artifact receipt")
      end
      spec
    rescue SystemCallError
      raise Error.integrity("cannot read locked package #{entry.name}")
    end
  end
end
