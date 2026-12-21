# frozen_string_literal: true

require "fileutils"

module Pray
  module CLI
    def add_command(name:, constraint: nil, path: nil)
      manifest_path_value = manifest_path
      manifest_text = Pray.read_manifest_text(manifest_path_value)
      manifest = Pray.parse_manifest(manifest_text)
      if manifest.packages.any? { |package| package.name == name }
        raise Error.manifest("package #{name} already exists")
      end

      declaration = Pray.format_package_declaration(
        ManifestPackage.new(name: name, constraint: constraint || "*", path: path)
      )
      Transaction.write_file(manifest_path_value, insert_manifest_statement(manifest_text, declaration))
    end

    def remove_command(name)
      raise Error.manifest("remove requires a package name") unless name

      manifest_path_value = manifest_path
      manifest_text = Pray.read_manifest_text(manifest_path_value)
      manifest = Pray.parse_manifest(manifest_text)
      unless manifest.packages.any? { |package| package.name == name }
        raise Error.manifest("package #{name} not found")
      end

      updated = remove_manifest_statement(manifest_text, name)
      unless Pray.parse_manifest(updated).packages == manifest.packages.reject { |p| p.name == name }
        raise Error.manifest("could not isolate package declaration")
      end
      Transaction.write_file(manifest_path_value, updated)
      install_command({locked: false, frozen: false, offline: false})
    end

    def list_command
      project = resolve_current_project
      lines = ["Package list"]
      project.packages.each do |package|
        lines << "#{package.declaration.name} #{package.spec.recorded_version} source=#{package_source_summary(package)} exports=#{format_list(package.selected_exports)}"
      end
      puts lines.join("\n")
    end

    def tree_command
      project = resolve_current_project
      package_map = project.packages.to_h { |package| [package.declaration.name, package] }
      lines = ["Dependency tree"]
      project.packages.each do |package|
        render_tree_node(package, package_map, 0, Set.new, lines)
      end
      puts lines.join("\n")
    end

    def package_command
      project = resolve_current_project
      allowed = PublishRemote.path_owned_package_names(project.manifest)
      packages = project.packages.select { |package| allowed.include?(package.declaration.name) }
      if packages.empty?
        raise Error.usage("no path packages to package; remote dependencies are not packed")
      end
      packages.each do |package|
        package.spec.require_release_version!
        output_path = Archive.package_archive_path(package.declaration.name, package.spec.version)
        Archive.write_package_archive(package, output_path)
      end
    end

    def explain_command(name)
      raise Error.resolution("explain requires a package name") unless name

      project = resolve_current_project
      package = project.packages.find { |entry| entry.declaration.name == name }
      raise Error.resolution("package #{name} not found") unless package

      lockfile = File.exist?(lockfile_path) ? Pray.read_lockfile(lockfile_path) : nil
      lockfile_package = lockfile&.package&.find { |entry| entry.name == name }

      lines = ["Package explanation"]
      lines << "name: #{package.declaration.name}"
      lines << "constraint: #{package.declaration.constraint}"
      lines << "resolved version: #{package.spec.recorded_version}"
      if package.registry_latest_version
        lines << "registry latest: #{package.registry_latest_version}"
      end
      lines << "source: #{package_source_summary(package)}"
      lines << "exports: #{format_list(package.selected_exports)}"
      required_dependencies = package.spec.dependencies.reject(&:optional).map(&:name)
      optional_referrals = package.spec.dependencies.select(&:optional).map do |dependency|
        "#{dependency.name} (#{dependency.constraint})"
      end
      lines << "dependencies: #{format_list(required_dependencies)}"
      lines << "optional referrals: #{format_list(optional_referrals)}"
      lines << "related prayers: #{format_list(package.spec.related)}"
      lines << "tree hash: #{package.tree_hash}"
      lines << "artifact hash: #{package.artifact_hash}"
      if lockfile_package
        lines << "lockfile version: #{lockfile_package.version}"
        lines << "lockfile path: #{lockfile_package.path}"
        lines << "lockfile exports: #{format_list(lockfile_package.exports)}"
      else
        lines << "lockfile record: missing"
      end
      puts lines.join("\n")
    end

    def outdated_command(arguments)
      previous_lockfile = File.exist?(lockfile_path) ? Pray.read_lockfile(lockfile_path) : nil
      project = resolve_current_project
      rendered = Render.render_project(project)
      latest_lockfile = build_lockfile(project, rendered)
      Terminal.println_stdout("Outdated packages")
      remote_lines = arguments.include?("--remote") ? GitFork.remote_lines(project) : []
      remote_lines.each { |line| Terminal.println_stdout(line) }
      if previous_lockfile && Pray.lockfiles_equivalent?(latest_lockfile, previous_lockfile)
        Terminal.println_stdout("All packages up to date") if remote_lines.empty?
      else
        Plan.package_summary_lines(previous_lockfile, latest_lockfile, project).each do |line|
          Terminal.println_stdout(line)
        end
      end
      local_lines = ApplyReport.outdated_local_lines(previous_lockfile, project)
      unless local_lines.empty?
        Terminal.println_stdout("Outdated local files")
        local_lines.each { |line| Terminal.println_stdout(line) }
      end
      fork_lines = Upstream.path_fork_drift_lines(project, previous_lockfile, ResolveOptions.new)
      unless fork_lines.empty?
        Terminal.println_stdout("Outdated path forks")
        fork_lines.each { |line| Terminal.println_stdout(line) }
      end
    end
  end
end
