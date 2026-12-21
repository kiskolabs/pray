# frozen_string_literal: true

module Pray
  module Render
    module_function

    def expected_file(project, file)
      bytes = file.bytes || File.binread(file.source)
      text = bytes.dup.force_encoding(Encoding::UTF_8)
      return bytes unless text.valid_encoding?

      package = project.packages.find { |p| p.spec.name == file.package }
      InputRender.substitute(text, project.manifest, package.spec, file.export, file.path)
    end

    def expected_provisioned_bytes(source, symbols, planned_bytes = nil)
      bytes = planned_bytes || File.binread(source)
      text = bytes.dup.force_encoding(Encoding::UTF_8)
      if text.valid_encoding?
        Substitute.substitute_pray_symbols(text, symbols)
      else
        bytes
      end
    end

    def planned_provisioned_files(project)
      planned = []
      collect_exact_file_bindings(project, planned)
      project.manifest.targets.each do |target|
        target.skills.each do |folder_root|
          destination_root = File.join(project.project_root, folder_root)
          project.packages.each do |package|
            next unless Environment.package_matches_environment?(package.declaration.groups, project.environment)
            next unless Destination.package_bound_to_tree?(package.declaration, target)

            collect_legacy_skill_files(project, package, destination_root, planned)
            collect_selected_export_files(project, package, destination_root, planned)
          end
        end
      end
      planned.sort_by! { |file| [file.path, file.package, file.export] }
      planned.each_cons(2) do |left, right|
        next unless left.path == right.path
        next if left.package == right.package && left.export == right.export

        raise Error.render(
          "provisioned destination `#{left.path}` has multiple owners: " \
          "package `#{left.package}` export `#{left.export}` and " \
          "package `#{right.package}` export `#{right.export}`"
        )
      end
      planned.uniq(&:path)
    end

    PlannedProvisionedFile = Struct.new(:path, :source, :package, :export, :bytes, keyword_init: true)

    def collect_exact_file_bindings(project, planned)
      project.packages.each do |package|
        destination = package.declaration.file
        next unless destination
        next unless Environment.package_matches_environment?(package.declaration.groups, project.environment)

        matched = false
        package.selected_exports.each do |export_name|
          export = package.spec.exports[export_name]
          next unless export&.kind == "file"

          source = File.join(package.root, export.path)
          bytes = package.git_fork_changes&.after&.[](export.path)
          raise Error.render("file export source missing: #{source}") unless bytes || File.file?(source)

          planned << PlannedProvisionedFile.new(
            path: destination,
            source: source,
            bytes: bytes,
            package: package.declaration.name,
            export: export_name
          )
          matched = true
          break
        end
        unless matched
          raise Error.render(
            "package #{package.declaration.name} has file: \"#{destination}\" but no selected file export"
          )
        end
      end
    end

    def collect_legacy_skill_files(project, package, destination_root, planned)
      package.spec.skills.each do |skill_name, skill|
        next if legacy_skill_covered_by_export?(package, skill)

        skill_files = package.skill_files[skill_name]
        raise Error.render("package #{package.declaration.name} has no indexed files for legacy skill #{skill_name}") unless skill_files

        collect_tree_files(
          project,
          File.join(package.root, skill.path),
          File.join(destination_root, skill_name),
          skill_files,
          [],
          [],
          package,
          skill_name,
          planned
        )
      end
    end

    def legacy_skill_covered_by_export?(package, skill)
      package.spec.exports.any? do |export_name, export|
        package.selected_exports.include?(export_name) &&
          %w[folder skill].include?(export.kind) &&
          export.path.delete_suffix("/") == skill.path.delete_suffix("/")
      end
    end

    def collect_selected_export_files(project, package, destination_root, planned)
      package.selected_exports.each do |export_name|
        export = package.spec.exports[export_name]
        next unless export

        case export.kind
        when "folder", "skill"
          indexed_files = package.skill_files[export_name]
          unless indexed_files
            raise Error.render("package #{package.declaration.name} has no indexed files for folder export #{export_name}")
          end

          destination_name = folder_destination_name(export_name, export.path)
          collect_tree_files(
            project,
            File.join(package.root, export.path),
            File.join(destination_root, destination_name),
            indexed_files,
            export.only || [],
            export.except || [],
            package,
            export_name,
            planned
          )
        when "file"
          next if package.declaration.file

          source = File.join(package.root, export.path)
          bytes = package.git_fork_changes&.after&.[](export.path)
          raise Error.render("file export source missing: #{source}") unless bytes || File.file?(source)

          destination = File.join(destination_root, export_name, File.basename(source))
          planned << PlannedProvisionedFile.new(
            path: relative_project_path(project, destination),
            source: source,
            bytes: bytes,
            package: package.declaration.name,
            export: export_name
          )
        end
      end
    end

    def folder_destination_name(export_name, export_path)
      File.basename(export_path.delete_suffix("/")).empty? ? export_name : File.basename(export_path.delete_suffix("/"))
    end

    def included_leaf?(declaration, relative)
      (declaration.only.empty? || declaration.only.include?(relative)) && !declaration.except.include?(relative)
    end

    def collect_tree_files(project, source_root, destination_root, relative_files, only, except, package, export_name, planned)
      raise Error.render("folder source directory missing: #{source_root}") unless package.git_fork_changes || File.directory?(source_root)
      raise Error.render("no files listed in package manifest for #{source_root}") if relative_files.empty?

      relative_root = relative_project_path(project, destination_root)
      matched = false
      relative_files.each do |relative|
        next if !only.empty? && !only.include?(relative)
        next if except.include?(relative)

        matched = true
        declaration = package.declaration
        next unless included_leaf?(declaration, relative)

        source = File.join(source_root, relative)
        bytes = package.git_fork_changes&.after&.[](source.delete_prefix("#{package.root}/"))
        raise Error.render("provisioned file missing: #{source}") unless bytes || File.file?(source)

        destination = Pathname(File.join(relative_root, relative)).cleanpath.to_s
        planned << PlannedProvisionedFile.new(
          path: destination,
          source: source,
          bytes: bytes,
          package: declaration.name,
          export: export_name
        )
      end

      if !matched && only.empty? && except.empty?
        raise Error.render("no files listed in package manifest for #{source_root}")
      end
    end

    def relative_project_path(project, absolute)
      Pathname(absolute).relative_path_from(Pathname(project.project_root)).to_s
    rescue ArgumentError
      absolute
    end
  end
end
