# frozen_string_literal: true

require "fileutils"

module Pray
  module CLI
    def install_command(flags, line_merges: nil)
      previous_lockfile = Pray.read_lockfile(lockfile_path) if !flags[:frozen] && File.exist?(lockfile_path)
      Pray.materialize_project(
        manifest_path: manifest_path,
        frozen: flags[:frozen],
        strict: flags[:strict],
        locked: flags[:locked],
        offline: flags[:offline],
        adopt: flags[:adopt],
        refresh: flags[:refresh],
        refresh_git_upstreams: flags[:refresh_git_upstreams],
        ignore_locked_versions: flags[:ignore_locked_versions],
        unlocked_packages: flags[:unlocked_packages],
        line_merges: line_merges,
        upstream_selection: flags[:upstream_selection]
      )
      return if flags[:frozen] || flags[:locked]

      project = resolve_current_project
      summary = ApplyReport.local_summary_lines(previous_lockfile, project)
      summary.each { |line| Terminal.println_stdout(line) }
      line_merges&.each do |name, paths|
        Terminal.println_stdout("#{name} line-merged: #{Upstream.format_fork_paths(paths, "paths")}")
      end
      summary
    end

    def render_command(flags)
      project = resolve_current_project
      project.packages.each { |package| GitFork.require_imported!(package) }
      rendered = Render.render_project(project)
      if flags[:check]
        ensure_rendered_outputs_current(project, rendered)
      else
        Render.write_rendered_targets(project, rendered, project.previous_lockfile)
      end
    end

    def verify_command(flags)
      project = resolve_current_project
      project.packages.each { |package| GitFork.require_imported!(package) }
      lockfile = ensure_existing_lockfile(lockfile_path)
      report = Verify.verify_project(project, lockfile, strict: flags[:strict])
      puts format_verification_report(report) unless report.clean?
    end

    def drift_command(flags)
      project = resolve_current_project
      lockfile = ensure_existing_lockfile(lockfile_path)
      report = if flags[:semantic]
        Verify.inspect_project(project, lockfile)
      else
        Verify.drift_project(project, lockfile)
      end
      puts format_drift_report(report) unless report.clean?
    end

    def format_command
      path = manifest_path
      original = Pray.read_manifest_text(path)
      manifest = Pray.parse_manifest(original)
      project = begin
        resolve_current_project(ResolveOptions.new(offline: true))
      rescue Error
        resolve_current_project
      end
      hints = FormatManifest.classify_format_hints(project)
      formatted = FormatManifest.format_recommended(manifest, hints)
      File.write(path, formatted) if formatted != original

      return unless File.exist?(lockfile_path)

      lockfile = Pray.read_lockfile(lockfile_path)
      lockfile.target.each do |target|
        target.outputs.each do |output|
          next unless File.exist?(output)

          original_output = File.read(output)
          formatted_output = format_marker_comments(Hashing.normalize_line_endings(original_output))
          File.write(output, formatted_output) if formatted_output != original_output
        end
      end
    end

    def plan_command(arguments)
      remote = arguments.include?("--remote")
      project = Invocation.resolve_current_project_with_git_refresh_fallback(
        ResolveOptions.new(refresh_source_revisions: remote, refresh_git_upstreams: remote, ignore_locked_versions: remote),
        allow_git_refresh_fallback: true
      )
      rendered = Render.render_project(project)
      lockfile = build_lockfile(project, rendered)
      previous_lockfile = project.previous_lockfile
      preview = Plan.build_materialization_preview(
        project, rendered, lockfile, lockfile_path, previous_lockfile
      )
      InputRender.plan(project, rendered).each { |line| puts line }
      Plan.print_materialization_report(preview, :plan)
    end

    def unlock_command(name)
      raise Error.manifest("unlock requires a package name") unless name

      project = resolve_current_project
      project.packages.each { |package| GitFork.require_imported!(package) }
      unless project.manifest.packages.any? { |entry| entry.name == name }
        raise Error.manifest("package #{name} not found")
      end

      previous_lockfile = Pray.read_lockfile(lockfile_path)
      rendered = Render.render_project(project)
      updated_lockfile = build_lockfile(project, rendered)
      merged_lockfile = merge_selected_package_update(previous_lockfile, updated_lockfile, name, project)
      Render.write_rendered_targets(project, rendered, previous_lockfile)
      Pray.write_lockfile(lockfile_path, merged_lockfile)
      Terminal.println_stdout("Unlocked #{name}")
    end

    def merge_selected_package_update(previous, updated, selected_package, project)
      by_name = project.packages.to_h { |entry| [entry.declaration.name, entry] }
      prior = previous.package.to_h { |entry| [entry.name, entry] }
      required = Set.new
      pending = [selected_package]
      pending.each do |name|
        next unless required.add?(name)

        by_name.fetch(name).spec.dependencies.each do |edge|
          next if edge.optional
          locked = prior[edge.name]
          pending << edge.name unless locked && Constraint.version_satisfies(locked.version, edge.constraint)
        end
      end
      updated.package = updated.package.map do |package|
        locked = prior[package.name]
        next package unless locked && package.name != selected_package
        next package if required.include?(package.name) && package.version != locked.version
        package.version = locked.version if by_name.fetch(package.name).declaration.path
        unless locked == package
          raise Error.integrity("cannot update #{selected_package} without changing locked package #{package.name}. " \
                                "Review the changes with `pray update --dry-run`.")
        end

        locked
      end
      updated
    end
  end
end
