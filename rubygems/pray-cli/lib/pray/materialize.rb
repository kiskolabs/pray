# frozen_string_literal: true

module Pray
  module Materialize
    module_function

    def materialize_project(**options, &)
      root = Invocation.invocation_context.project_root
      return Transaction.check(root) { materialize_in_transaction(**options) } if options[:frozen]

      Transaction.run(root) { materialize_in_transaction(**options, &) }
    end

    def materialize_in_transaction(
      manifest_path: nil,
      before_render: nil,
      repair_legacy: false,
      adopt: false,
      frozen: false,
      strict: false,
      locked: false,
      offline: false,
      refresh: false,
      ignore_locked_versions: false,
      unlocked_packages: nil,
      refresh_git_upstreams: false,
      line_merges: nil,
      upstream_selection: nil
    )
      locked ||= frozen
      raise Error.usage("--adopt cannot be combined with --locked or --frozen") if adopt && locked

      context = Invocation.invocation_context
      manifest_path = File.expand_path(manifest_path || context.manifest_path)
      unless File.exist?(manifest_path)
        raise Error.manifest("missing #{manifest_path}")
      end

      project_root = context.project_root
      manifest = Pray.read_manifest_text(manifest_path)
      lockfile_path = default_lockfile_path(project_root)
      lock = TransactionJournal.snapshot(lockfile_path)
      if repair_legacy && !locked && !adopt && lock&.include?("pray 1.27.0")
        candidate = restore_source(manifest, lock)
        if candidate
          Transaction.replace(lockfile_path, lock, candidate)
          lock = candidate
        end
      end
      options = ResolveOptions.new(
        offline: offline,
        strict: strict,
        adopt: adopt,
        refresh: refresh,
        refresh_source_revisions: refresh,
        refresh_git_upstreams: refresh_git_upstreams,
        ignore_locked_versions: ignore_locked_versions,
        unlocked_packages: unlocked_packages ? Set.new(unlocked_packages) : Set.new,
        environment: context.environment
      )
      project = GitRefresh.with_fallback(options, lockfile_path, !locked) do |attempt|
        Resolve.resolve_project_in_context(manifest_path, project_root, attempt)
      end
      if adopt && project.packages.none? { |package| package.git_upstream && package.git_fork_changes }
        raise Error.resolution("--adopt requires a first Git fork import with a commit pin")
      end
      previous_lockfile = project.previous_lockfile
      unless locked || frozen
        if Upstream.apply_path_upstream_refreshes(project, previous_lockfile, upstream_selection, options, line_merges: line_merges)
          project = Resolve.resolve_project_in_context(manifest_path, project_root, options)
          previous_lockfile = project.previous_lockfile
        end
      end
      before_render&.call(project)
      rendered = Render.render_project(project)
      next_lockfile = build_lockfile(project, rendered)
      if candidate && previous_lockfile.canonicalized.package != next_lockfile.canonicalized.package
        raise Error.verify("legacy repair would change package pins")
      end

      if locked
        unless File.exist?(lockfile_path)
          raise Error.verify("missing Prayfile.lock; run install first")
        end
        existing = previous_lockfile
        if frozen
          rendered.each do |target|
            path = File.join(project.project_root, target.path)
            retired = RenderReconcile.retired_span_checksums(existing, target)
            unless RenderReconcile.current?(path, target.path, target.content, retired, existing)
              raise Error.render(
                "#{path} is stale; rerun install to regenerate it or plan to inspect the diff"
              )
            end
          end
          RenderDest.validate_destinations!(project, existing).each do |file, status|
            next if status == :unchanged

            raise Error.render("Provisioned file `#{file.path}` is missing or stale. Run `pray plan` to inspect the change.")
          end
        end
        unless Pray.lockfiles_equivalent?(existing, next_lockfile)
          raise Error.verify("lockfile needs update; rerun install to refresh Prayfile.lock")
        end
        return if frozen
      end

      GitFork.apply(project, line_merges: line_merges) unless locked
      Render.write_rendered_targets(project, rendered, previous_lockfile)
      UpdatePreview.verify_local(project, applied: !locked)
      unless Pray.read_manifest_text(manifest_path) == manifest && TransactionJournal.snapshot(lockfile_path) == lock
        raise Error.integrity("project changed during install. Run `pray plan` again.")
      end
      return if locked

      yield project if block_given?
      return if !candidate && previous_lockfile && Pray.lockfiles_equivalent?(previous_lockfile, next_lockfile)

      Transaction.replace(lockfile_path, lock, LockfileIO.serialize_lockfile(next_lockfile).b)
    end

    def restore_source(manifest, lock)
      candidate = "source = []\n".b + lock
      old = LockfileIO.parse_lockfile(candidate.dup.force_encoding("UTF-8"), complete: true)
      return unless old.generated_by == "pray 1.27.0" && old.prayfile_lock == "1" && old.spec == "0.1"

      recipe = Pray.parse_manifest(manifest)
      return unless recipe.sources.empty? && !recipe.packages.empty?
      return unless recipe.packages.all? { |p| p.path && !p.source && !p.git }
      return if old.package.empty? || old.package.any? { |p| p.source || p.upstream || p.git_upstream || p.artifact != "path:#{p.path}" }

      candidate
    rescue Error
      # A complete lock already has source. Leave ordinary parse errors to the reader.
      nil
    end

    def build_lockfile(project, rendered)
      LockfileIO.build_lockfile(
        project.manifest_hash,
        project.environment,
        project.project_root,
        project.manifest.sources,
        project.manifest.targets,
        rendered,
        project.packages,
        project.source_revisions,
        project.source_host_keys,
        project
      )
    end

    def default_manifest_path(working_directory = Dir.pwd)
      File.join(working_directory, "Prayfile")
    end

    def default_lockfile_path(project_root)
      File.join(project_root, "Prayfile.lock")
    end

    def project_root_from_manifest(manifest_path)
      Resolve.project_root_from_manifest(manifest_path)
    end
  end

  module_function

  def materialize_project(...) = Materialize.materialize_project(...)
  def default_manifest_path(...) = Materialize.default_manifest_path(...)
  def default_lockfile_path(...) = Materialize.default_lockfile_path(...)
  def project_root_from_manifest(...) = Materialize.project_root_from_manifest(...)
  def resolve_project(...) = Resolve.resolve_project(...)
  def render_project(...) = Render.render_project(...)
  def inspect_project(...) = Verify.inspect_project(...)
  def inspect_locked_destinations(...) = Verify.inspect_locked_destinations(...)
  def verify_project(...) = Verify.verify_project(...)
  def drift_project(...) = Verify.drift_project(...)
end
