# frozen_string_literal: true

require_relative "../../update_preview"
require_relative "../../update_diff"

module Pray
  module CLI
    def update_arguments(arguments)
      flags = {}
      args = arguments.dup
      until args.empty?
        argument = args.shift
        case argument
        when "--expect"
          value = args.shift
          if flags[:expect] || !value&.match?(/\A[0-9a-f]{24}\z/)
            raise Error.unsupported("--expect requires one ID of 24 lowercase hexadecimal digits")
          end
          flags[:expect] = value
        when "--dry-run", "--diff", "--latest", "--offline"
          flags[argument] = true
        else
          raise Error.unsupported("unknown update flag: #{argument}") if argument.start_with?("--")
          raise Error.unsupported("unexpected update argument: #{argument}") if flags[:package]

          flags[:package] = argument
        end
      end
      raise Error.unsupported("--diff requires --dry-run") if flags["--diff"] && !flags["--dry-run"]

      flags
    end

    def verify_update_files(manifest, lock)
      return if Pray.read_manifest_text(manifest_path) == manifest && TransactionJournal.snapshot(lockfile_path) == lock

      raise Error.integrity("project changed during update. Run the preview again.")
    end

    def update_command(arguments)
      flags = update_arguments(arguments)
      package = flags[:package]
      before = Pray.read_manifest_text(manifest_path)
      lock = TransactionJournal.snapshot(lockfile_path)
      if package && Pray.parse_manifest(before).packages.none? { |entry| entry.name == package }
        raise Error.manifest("package #{package} not found")
      end
      options = ResolveOptions.new(
        offline: !!flags["--offline"], refresh: true, refresh_source_revisions: true, refresh_git_upstreams: true,
        ignore_locked_versions: package.nil?, unlocked_packages: package ? Set[package] : Set.new
      )
      options.update_manifest = flags["--latest"] ? latest_manifest(package, options, before) : before
      project = resolve_current_project(options)
      rendered = Render.render_project(project)
      updated = build_lockfile(project, rendered)
      previous = project.previous_lockfile
      updated = merge_selected_package_update(previous, updated, package) if previous && package
      preview = Plan.build_materialization_preview(project, rendered, updated, lockfile_path, previous)
      id = UpdatePreview.project_id(project, updated, package, before, options.update_manifest, lock)
      if flags[:expect] && flags[:expect] != id
        raise Error.integrity("update plan mismatch: expected #{flags[:expect]}, computed #{id}")
      end
      verify_update_files(before, lock)
      UpdatePreview.verify_local(project)
      if flags["--dry-run"]
        Plan.print_materialization_report(preview, :plan) unless Terminal.quiet?
        print UpdateDiff.display(project) if flags["--diff"] && !Terminal.quiet?
        puts "plan: #{id}"
        return
      end

      lines = {}
      GitFork.apply(project, line_merges: lines)
      Render.write_rendered_targets(project, rendered, previous)
      Transaction.replace(manifest_path, before.b, options.update_manifest.b)
      serialized = LockfileIO.serialize_lockfile(updated).b
      unless Transaction.replace(lockfile_path, lock, serialized)
        raise Error.render("update requires a project write transaction")
      end
      UpdatePreview.verify_local(project, applied: true)
      verify_update_files(options.update_manifest, serialized)
      ApplyReport.local_summary_lines(previous, project).each { |line| Terminal.println_stdout(line) }
      lines.each do |name, paths|
        Terminal.println_stdout("#{name} line-merged: #{Upstream.format_fork_paths(paths, "paths")}")
      end
    end
  end
end
