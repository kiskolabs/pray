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
        when "--dry-run", "--diff", "--latest", "--offline", "--json"
          flags[argument] = true
        else
          raise Error.unsupported("unknown update flag: #{argument}") if argument.start_with?("--")
          raise Error.unsupported("unexpected update argument: #{argument}") if flags[:package]

          flags[:package] = argument
        end
      end
      raise Error.unsupported("--diff requires --dry-run") if flags["--diff"] && !flags["--dry-run"]

      raise Error.unsupported("--json requires --dry-run") if flags["--json"] && !flags["--dry-run"]
      raise Error.unsupported("--json is not supported with --diff") if flags["--json"] && flags["--diff"]

      flags
    end

    def verify_update_files(manifest, lock)
      return if Pray.read_manifest_text(manifest_path) == manifest && TransactionJournal.snapshot(lockfile_path) == lock

      raise Error.integrity("project changed during update. Run the preview again.")
    end

    def update_command(arguments)
      flags = update_arguments(arguments)
      root = Invocation.invocation_context.project_root
      reports = [] unless flags["--json"]
      if flags["--dry-run"]
        Transaction.check(root) { execute_update(flags, reports) }
      else
        Transaction.run(root) { execute_update(flags, reports) }
        reports.each(&:call)
      end
    rescue Error, SystemCallError => error
      raise unless arguments.include?("--json") && arguments.include?("--dry-run")

      category = error.is_a?(Error) ? error.category : :io
      failure = Error.new(category, "update preview failed")
      conflict = category == :resolution && error.message.include?("upstream merge conflict")
      puts JSON.generate(version: 1, plan_id: nil, plan: nil, conflicts: conflict, error: failure.exit_code)
      raise failure
    end

    def execute_update(flags, reports)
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
      options.update_manifest = before
      project = if flags["--latest"]
        latest_project(package, options, before, reports)
      else
        resolve_current_project(options)
      end
      ResolutionSession.progress("Preparing update...")
      rendered = Render.render_project(project)
      updated = build_lockfile(project, rendered)
      previous = project.previous_lockfile
      updated = merge_selected_package_update(previous, updated, package, project) if previous && package
      preview = Plan.build_materialization_preview(project, rendered, updated, lockfile_path, previous)
      if previous
        planned = preview.provisioned.to_h
        RenderDest.each_dropped(project, previous, planned) { |path| preview.provisioned << [path, "remove"] }
      end
      plan = UpdatePreview.project_plan(project, updated, package, before, options.update_manifest, lock)
      canonical = UpdatePreview.canonical_json(plan)
      id = Digest::SHA256.hexdigest(canonical)[0, 24]
      if flags[:expect] && flags[:expect] != id
        raise Error.integrity("update plan mismatch: expected #{flags[:expect]}, computed #{id}")
      end
      verify_update_files(before, lock)
      UpdatePreview.verify_local(project)
      if flags["--dry-run"]
        reports&.each(&:call)
        return print_update_preview(flags, project, preview, canonical, id)
      end

      lines = apply_update(project, rendered, previous, updated, before, options.update_manifest, lock)
      reports << -> { print_installed_update(preview, lines) }
    end

    def apply_update(project, rendered, previous, updated, before, manifest, lock)
      ResolutionSession.progress("Applying update...")
      lines = {}
      GitFork.apply(project, line_merges: lines)
      Render.write_rendered_targets(project, rendered, previous)
      Transaction.replace(manifest_path, before.b, manifest.b)
      serialized = if previous && Pray.lockfiles_equivalent?(updated, previous)
        lock
      else
        LockfileIO.serialize_lockfile(updated).b
      end
      unless Transaction.replace(lockfile_path, lock, serialized)
        raise Error.render("update requires a project write transaction")
      end
      UpdatePreview.verify_local(project, applied: true)
      verify_update_files(manifest, serialized)
      lines
    end

    def print_installed_update(preview, lines)
      print_update_destinations(preview, :install)
      lines.each do |name, paths|
        Terminal.println_stdout("#{name} line-merged: #{Upstream.format_fork_paths(paths, "paths")}")
      end
    end

    def print_update_destinations(preview, mode)
      return if Terminal.quiet?

      Plan.print_materialization_report(preview, mode)
      paths = (preview.targets + preview.provisioned).filter_map { |path, status| path unless status == "unchanged" }
      Terminal.println_stdout("rendered files affected: #{paths.empty? ? "none" : paths.uniq.sort.join(", ")}")
    end

    def print_update_preview(flags, project, preview, canonical, id)
      if flags["--json"]
        puts JSON.generate(version: 1, plan_id: id, plan: JSON.parse(canonical), omitted_paths: 0, conflicts: false)
        return
      end
      print_update_destinations(preview, :plan)
      print UpdateDiff.display(project) if flags["--diff"] && !Terminal.quiet?
      puts "plan: #{id}"
    end
  end
end
