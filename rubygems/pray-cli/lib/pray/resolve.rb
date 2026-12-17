# frozen_string_literal: true

module Pray
  ResolvedProject = Struct.new(
    :manifest_path, :project_root, :manifest, :manifest_hash, :packages,
    :local_files, :source_revisions, :source_host_keys, :environment, :previous_lockfile
  ) do
    def lockfile_hash
      manifest_hash
    end
  end

  ResolvedPackage = Struct.new(
    :declaration, :root, :spec, :tree_hash, :artifact_hash, :artifact,
    :selected_exports, :source_checksum, :export_bodies, :skill_files,
    :signer_fingerprint, :registry_latest_version, :upstream, :git_upstream, :git_fork_changes
  )

  ResolvedLocalFile = Struct.new(
    :path, :manifest_path, :content, :source_checksum, :position, :optional
  )

  module Resolve
    module_function

    def project_root_from_manifest(manifest_path)
      parent = File.dirname(manifest_path)
      (parent.empty? || parent == ".") ? "." : parent
    end

    def canonical_project_root(manifest_path)
      root = project_root_from_manifest(manifest_path)
      return Pathname(root).cleanpath.to_s if Pathname(root).absolute?

      File.expand_path(root)
    end

    def resolve_project(manifest_path, offline: false, refresh: false, environment: nil)
      options = ResolveOptions.new(offline: offline, refresh: refresh, environment: environment)
      resolve_project_with_options(manifest_path, options)
    end

    def resolve_project_with_options(manifest_path, options = ResolveOptions.new)
      project_root = canonical_project_root(manifest_path)
      resolve_project_in_context(manifest_path, project_root, options)
    end

    def resolve_project_in_context(manifest_path, project_root, options = ResolveOptions.new)
      user_config = Config.load_user_config
      lockfile_path = File.join(project_root, "Prayfile.lock")
      lockfile_hints = File.exist?(lockfile_path) ? Pray.read_lockfile(lockfile_path) : nil
      manifest_text = Pray.read_manifest_text(manifest_path)
      manifest = Pray.parse_manifest(manifest_text)
      manifest.deprecation_warnings.each { |warning| warn(warning) }
      Environment.validate_environment(manifest, options.environment)
      manifest_hash = manifest.manifest_hash
      sources = source_map(manifest.sources)
      git_sources = GitSources.prepare_git_sources(
        project_root,
        manifest.sources,
        lockfile_hints,
        refresh: options.refresh || options.refresh_source_revisions,
        offline: options.offline
      )
      host_sources = HostSourceSet.new(project_root, options)
      source_host_keys = Trust.prepare_source_host_keys(manifest.sources)

      packages = []
      seen = {}
      errors = []
      manifest.packages.each do |declaration|
        package = resolve_package(
          project_root,
          sources,
          git_sources,
          host_sources,
          user_config,
          declaration,
          lockfile_hints,
          options: options
        )
        if seen[package.declaration.name]
          raise Error.resolution("duplicate package declaration: #{package.declaration.name}")
        end

        seen[package.declaration.name] = true
        packages << package
      rescue Error => error
        errors << "#{declaration.name}: #{error.message}"
      end
      raise Error.resolution(errors.join("\n")) unless errors.empty?
      PackageSpec.warn_resolved_deprecations(packages)

      local_files = []
      local_errors = []
      manifest.local.each do |local|
        next unless Destination.local_compose_embed?(manifest, local)
        local_files << resolve_local_file(project_root, local)
      rescue Error => error
        local_errors << "local #{local.path}: #{error.message}"
      end
      raise Error.resolution(local_errors.join("\n")) unless local_errors.empty?

      ResolveDeps.reject_dependency_cycles(packages)
      ResolveDeps.validate_optional_referrals(packages)
      source_revisions = git_sources.revisions.merge(host_sources.versions)

      ResolvedProject.new(
        manifest_path: manifest_path,
        project_root: project_root,
        manifest: manifest,
        manifest_hash: manifest_hash,
        packages: packages,
        local_files: local_files,
        source_revisions: source_revisions,
        source_host_keys: source_host_keys,
        environment: options.environment,
        previous_lockfile: lockfile_hints
      )
    end

    def resolve_project_with_git_refresh_fallback(
      manifest_path,
      offline: false,
      refresh: false,
      allow_git_refresh_fallback: false,
      environment: nil
    )
      options = ResolveOptions.new(offline: offline, refresh: refresh, environment: environment)
      resolve_project_with_options(manifest_path, options)
    rescue Error => error
      if allow_git_refresh_fallback &&
          !offline &&
          !refresh &&
          resolution_may_benefit_from_git_source_refresh?(error)
        refreshed = ResolveOptions.new(offline: offline, refresh: true, environment: environment)
        begin
          resolve_project_with_options(manifest_path, refreshed)
        rescue Error => retry_error
          raise GitRefresh.annotate_failed_refresh(
            File.join(File.dirname(File.expand_path(manifest_path)), "Prayfile.lock"),
            retry_error
          )
        end
      else
        raise
      end
    end

    def resolution_may_benefit_from_git_source_refresh?(error)
      GitRefresh.resolution_may_benefit_from_git_source_refresh?(error)
    end

    def resolve_package(project_root, sources, git_sources, host_sources, user_config, declaration, lockfile, offline: false, options: nil)
      options ||= ResolveOptions.new(offline: offline)
      root, registry_latest_version, artifact = resolve_package_root_with_metadata(
        project_root, sources, git_sources, host_sources, user_config, declaration, lockfile, options
      )
      spec_path = find_prayspec_file(root)
      spec_text = SourcePath.read(root, File.basename(spec_path), "package specification").force_encoding(Encoding::UTF_8)
      spec = Pray.parse_package_spec(spec_text)
      if spec.name != declaration.name
        raise Error.resolution(
          "package path #{root.inspect} declares #{spec.name.inspect}, expected #{declaration.name.inspect}"
        )
      end
      spec.satisfy_constraint!(declaration.constraint)

      previous = lockfile&.package&.find { |entry| entry.name == declaration.name }
      fork = GitFork.resolve(declaration, spec, spec_path, spec_text, root, previous, options)
      selected_exports = select_exports(declaration, spec)
      file_bytes = fork&.files || load_package_file_bytes(root, spec)
      tree_hash = PackageSpec.tree_hash_from_file_bytes(file_bytes)
      export_bodies = load_export_bodies(file_bytes, spec, selected_exports)
      skill_files = build_skill_file_index(spec)

      ResolvedPackage.new(
        declaration: declaration,
        root: root,
        spec: spec,
        tree_hash: tree_hash,
        artifact_hash: tree_hash,
        artifact: artifact || "path:#{File.dirname(spec_path)}",
        selected_exports: selected_exports,
        source_checksum: tree_hash,
        export_bodies: export_bodies,
        skill_files: skill_files,
        signer_fingerprint: nil,
        registry_latest_version: registry_latest_version,
        git_upstream: fork&.lock,
        git_fork_changes: fork&.changes,
        upstream: Upstream.lock_path(
          project_root, sources, git_sources, host_sources, user_config, declaration, spec, lockfile, options
        )
      )
    end

    def resolve_package_root_with_metadata(
      project_root, sources, git_sources, host_sources, user_config, declaration, lockfile, options = nil
    )
      options ||= ResolveOptions.new
      offline = options.offline
      preferred_version = options.preferred_lock_version(lockfile, declaration.name)
      if (local_path = user_config.local.package[declaration.name])
        return [SourcePath.declared_directory(project_root, local_path, "package directory"), nil]
      end
      if declaration.path
        return [SourcePath.declared_directory(project_root, declaration.path, "package directory"), nil]
      end
      return [ResolveTarball.package_root(project_root, declaration.tarball, offline: offline), nil] if declaration.tarball
      source_name = ResolveSource.implied_source_name(declaration, sources)
      if source_name
        source = sources[source_name]
        raise Error.resolution("unknown source: #{source_name}") unless source

        if (local_path = user_config.local.source[source_name])
          source_root = File.expand_path(local_path, project_root)
          resolved = Registry.resolve_local_registry_package_root(
            project_root,
            "local:#{source_name}",
            source_root,
            declaration,
            preferred_version: preferred_version,
            offline: offline
          )
          return [resolved.root, resolved.registry_latest_version]
        end

        case source.kind
        when "path"
          directory = LocalPrayer.path_source_package_directory(source_name, declaration.name)
          relative = File.join(source.url, directory)
          return [SourcePath.declared_directory(project_root, relative, "package directory"), nil]
        when *SourceRootLocator::HOST_SOURCE_KINDS
          return host_sources.package_root(source, declaration.name)
        when "registry", "static index"
          resolved = Registry.resolve_registry_package_root(
            project_root,
            source.url,
            declaration,
            preferred_version: preferred_version,
            offline: offline
          )
          return [resolved.root, resolved.registry_latest_version]
        when "pray_ssh"
          raise Error.unsupported("pray_ssh sources are not implemented yet in pray-cli Ruby")
        when "git"
          checkout = git_sources[source.name]
          raise Error.resolution("git source #{source.name} was not prepared") unless checkout

          clone_url = source.url.delete_prefix("git+")
          distribution_root = GitSources.resolve_distribution_root(checkout.cache_directory, checkout.subdir)
          source_key = checkout.revision.to_s.empty? ? clone_url : "#{clone_url}@#{checkout.revision}"
          resolved = begin
            Registry.resolve_local_registry_package_root(
              project_root,
              source_key,
              distribution_root,
              declaration,
              preferred_version: preferred_version,
              offline: offline
            )
          rescue Error => error
            raise GitRefresh.annotate_missing_git_catalog(
              error,
              package_name: declaration.name,
              source_name: source.name,
              revision: checkout.revision
            )
          end
          return [resolved.root, resolved.registry_latest_version]
        else
          raise Error.unsupported("source kind #{source.kind} not implemented yet")
        end
      end

      raise Error.unsupported("remote sources are not implemented yet") if declaration.git || declaration.oci

      slug = declaration.name.tr("/", "-")
      [SourcePath.declared_directory(project_root, slug, "package directory"), nil]
    end

    def resolve_package_root(project_root, sources, git_sources, host_sources, user_config, declaration, lockfile = nil)
      resolve_package_root_with_metadata(
        project_root, sources, git_sources, host_sources, user_config, declaration, lockfile
      ).first
    end

    def find_prayspec_file(root)
      found = nil
      Dir.each_child(root) do |entry|
        next unless File.extname(entry) == ".prayspec"

        path = File.join(root, entry)
        next unless File.file?(path)
        raise Error.resolution("multiple prayspec files found in #{root.inspect}") if found

        found = path
      end
      found || raise(Error.resolution("no prayspec file found in #{root.inspect}"))
    end

    def source_map(sources)
      sources.to_h { |source| [source.name, source] }
    end

    def select_exports(declaration, spec)
      ResolveExports.select_exports(declaration, spec)
    end

    def load_export_bodies(file_bytes, spec, selected_exports)
      ResolveExports.load_export_bodies(file_bytes, spec, selected_exports)
    end

    def load_package_file_bytes(root, spec)
      spec.files.to_h { |file| [file, SourcePath.read(root, file, "package file")] }
    end

    def build_skill_file_index(spec)
      index = {}
      spec.exports.each do |export_name, export|
        next unless %w[folder skill].include?(export.kind)

        folder_prefix = export.path.delete_suffix("/")
        files = indexed_files_under_prefix(spec.files, folder_prefix)
        index[export_name] = files unless files.empty?
      end
      spec.skills.each do |skill_name, skill|
        next if index.key?(skill_name)

        skill_prefix = skill.path.delete_suffix("/")
        files = indexed_files_under_prefix(spec.files, skill_prefix)
        index[skill_name] = files unless files.empty?
      end
      index
    end

    def indexed_files_under_prefix(files, prefix)
      files.filter_map { |file| skill_relative_file(file, prefix) }
    end

    def skill_relative_file(file, skill_prefix)
      file.delete_prefix("#{skill_prefix.delete_suffix("/")}/") if file.start_with?("#{skill_prefix.delete_suffix("/")}/")
    end
  end
end
