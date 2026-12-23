# frozen_string_literal: true

module Pray
  module Materialize
    module_function

    def materialize_project(**options)
      root = Invocation.invocation_context.project_root
      return Transaction.check(root) { materialize_in_transaction(**options) } if options[:frozen]

      Transaction.run(root) { materialize_in_transaction(**options) }
    end

    def materialize_in_transaction(
      manifest_path: nil,
      frozen: false,
      strict: false,
      locked: false,
      offline: false,
      adopt: false,
      refresh: false,
      ignore_locked_versions: false,
      unlocked_packages: nil,
      refresh_git_upstreams: false,
      line_merges: nil,
      upstream_selection: nil
    )
      locked ||= frozen
      context = Invocation.invocation_context
      manifest_path = File.expand_path(manifest_path || context.manifest_path)
      unless File.exist?(manifest_path)
        raise Error.manifest("missing #{manifest_path}")
      end

      project_root = context.project_root
      manifest = Pray.read_manifest_text(manifest_path)
      lockfile_path = default_lockfile_path(project_root)
      lock = TransactionJournal.snapshot(lockfile_path)
      options = ResolveOptions.new(
        offline: offline,
        strict: strict,
        refresh: refresh,
        refresh_source_revisions: refresh,
        refresh_git_upstreams: refresh_git_upstreams,
        adopt_git_forks: adopt,
        ignore_locked_versions: ignore_locked_versions,
        unlocked_packages: unlocked_packages ? Set.new(unlocked_packages) : Set.new,
        environment: context.environment
      )
      allow_git_refresh_fallback = !locked && !frozen
      project = begin
        Resolve.resolve_project_in_context(manifest_path, project_root, options)
      rescue Error => error
        if allow_git_refresh_fallback &&
            !offline &&
            !refresh &&
            GitRefresh.resolution_may_benefit_from_git_source_refresh?(error)
          refreshed = options.dup
          refreshed.refresh = true
          begin
            Resolve.resolve_project_in_context(manifest_path, project_root, refreshed)
          rescue Error => retry_error
            raise GitRefresh.annotate_failed_refresh(
              default_lockfile_path(project_root),
              retry_error
            )
          end
        else
          raise
        end
      end
      previous_lockfile = project.previous_lockfile
      unless locked || frozen
        if Upstream.apply_path_upstream_refreshes(project, previous_lockfile, upstream_selection, options, line_merges: line_merges)
          project = Resolve.resolve_project_in_context(manifest_path, project_root, options)
          previous_lockfile = project.previous_lockfile
        end
      end
      rendered = Render.render_project(project)
      next_lockfile = LockfileIO.build_lockfile(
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

      if locked
        unless File.exist?(lockfile_path)
          raise Error.verify("missing Prayfile.lock; run install first")
        end
        existing = previous_lockfile
        if frozen
          rendered.each do |target|
            path = File.join(project.project_root, target.path)
            retired = RenderReconcile.retired_span_checksums(existing, target)
            unless RenderReconcile.current?(path, target.path, target.content, retired)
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
      return if locked || (previous_lockfile && Pray.lockfiles_equivalent?(previous_lockfile, next_lockfile))

      Transaction.replace(lockfile_path, lock, LockfileIO.serialize_lockfile(next_lockfile).b)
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
