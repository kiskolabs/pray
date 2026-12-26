# frozen_string_literal: true

module Pray
  module Resolve
    module_function

    def find_prayspec_file(root)
      found = nil
      Dir.each_child(root) do |entry|
        next unless File.extname(entry) == ".prayspec"

        path = File.join(root, entry)
        status = File.lstat(path)
        next if status.directory?
        raise Error.integrity("prayspec is not a regular file: #{path}") unless status.file?

        raise Error.resolution("multiple prayspec files found in #{root.inspect}") if found

        found = path
      end
      found || raise(Error.resolution("no prayspec file found in #{root.inspect}"))
    end

    def resolve_package(project_root, sources, git_sources, host_sources, user_config, declaration, lockfile, offline: false, options: nil)
      options ||= ResolveOptions.new(offline: offline)
      root, registry_latest_version, artifact, artifact_hash, publisher = resolve_package_root_with_metadata(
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

      spec, fork, upstream = resolve_fork(
        project_root, sources, git_sources, host_sources, user_config, declaration, lockfile, options, spec, spec_path, spec_text, root
      )
      selected_exports = select_exports(declaration, spec)
      file_bytes = fork&.files || load_package_file_bytes(root, spec)
      InputRender.scan(spec, file_bytes)
      tree_hash = PackageSpec.tree_hash_from_file_bytes(file_bytes)
      export_bodies = load_export_bodies(file_bytes, spec, selected_exports)
      skill_files = build_skill_file_index(spec)

      ResolvedPackage.new(
        declaration: declaration,
        root: root,
        spec: spec,
        tree_hash: tree_hash,
        artifact_hash: artifact_hash || tree_hash,
        artifact: artifact || "path:#{File.dirname(spec_path)}",
        selected_exports: selected_exports,
        source_checksum: tree_hash,
        export_bodies: export_bodies,
        skill_files: skill_files,
        signer_fingerprint: publisher,
        registry_latest_version: registry_latest_version,
        git_upstream: fork&.lock,
        git_fork_changes: fork&.changes,
        spec_before: spec_text,
        invalid_document: PackageLicense.invalid_document(file_bytes),
        upstream: upstream
      )
    end

    def resolve_fork(project_root, sources, git_sources, host_sources, user_config, declaration, lockfile, options,
      spec, spec_path, spec_text, root)
      previous = lockfile&.package&.find { |entry| entry.name == declaration.name }
      fork = GitFork.resolve(declaration, spec, spec_path, spec_text, root, previous, options)
      if declaration.path && spec.upstream && (constraint = options.upstream_constraints[declaration.name])
        spec.upstream.constraint = constraint
      end
      upstream, selected = Upstream.lock_path(
        project_root, sources, git_sources, host_sources, user_config, declaration, spec, lockfile, options
      )
      if selected && options.update_manifest && (options.ignore_locked_versions || options.unlocked_packages.include?(spec.name))
        spec, fork = Upstream.plan_refresh(spec, root, spec_path, spec_text, previous&.upstream, selected, upstream, options) do |pin|
          named = ManifestPackage.new(name: pin.name, constraint: "= #{pin.version}", source: pin.source)
          resolve_package(project_root, sources, git_sources, host_sources, user_config, named, lockfile, options: options)
        end
      end
      [spec, fork, upstream]
    end
  end
end
