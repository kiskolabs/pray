# frozen_string_literal: true

module Pray
  module GitFork
    Result = Struct.new(:lock, :files, :changes)
    Changes = Struct.new(:spec_path, :spec_before, :before, :after, :line_merged, :base, :upstream, :spec_after)

    module_function

    def resolve(declaration, spec, spec_path, spec_text, root, previous, options)
      return unless declaration.path && spec.git_upstream

      upstream = spec.git_upstream
      refresh = options.refresh_git_upstreams &&
        (options.ignore_locked_versions || options.unlocked_packages.include?(declaration.name))
      base, selected = select_snapshots(upstream, declaration.name, previous, refresh, options.offline)
      unchanged = !selected
      selected ||= base if refresh && options.update_manifest
      return Result.new(base.lock) unless selected

      before = mapped(upstream, base&.files || {})
      after = mapped(upstream, selected.files)
      paths = before.keys | after.keys
      local = local_files(root, paths)
      before = adoption_base(declaration.name, upstream, after) if !base && options.adopt_git_forks && !local.empty?
      line_merged = []
      merged = merge_files(declaration.name, before, after, local, base&.lock&.commit, selected.lock.commit, line_merged)

      files, next_spec = combined_files(root, spec, paths, merged, unchanged, local, spec_text)
      Result.new(selected.lock, files, Changes.new(spec_path, spec_text.b, local, files, line_merged, before, after, next_spec))
    end

    def combined_files(root, spec, paths, merged, unchanged, local, spec_text)
      files = (spec.files - paths).to_h { |path| [path, SourcePath.read(root, path, "package file")] }
      local.merge!(files)
      files.merge!(merged)
      return [files, spec_text.b] if unchanged && (spec.files - files.keys).empty?

      spec.files = files.keys.sort
      spec.validate_relative_paths!
      [files, PackageSpecRender.render_package_spec(spec).b]
    end

    def merge_files(name, before, after, local, base, selected, line_merged)
      merged, conflicts = Upstream.merge_file_trees(before, after, local, line_merged: line_merged)
      return merged if conflicts.empty?

      details = Upstream.format_fork_entries(conflicts, "conflicts", &:describe)
      transition = base ? "refreshing #{base} to #{selected}" : "importing #{selected}"
      hint = base ? "" : ADOPTION_HINT
      raise Error.resolution("upstream merge conflict for #{name} while #{transition} in #{details}#{hint}")
    end

    ADOPTION_HINT = ". To adopt an edited copy, pin `commit:` to the revision it came from " \
      "and run `pray install --adopt`"

    # The pin is the copy's source, so a difference is a local edit and an absence a deletion.
    def adoption_base(name, upstream, pinned)
      return pinned if upstream.fixed?

      raise Error.resolution("`--adopt` needs a `commit:` pin for #{name}: pin the revision the copy came from")
    end

    def select_snapshots(upstream, name, previous, refresh, offline)
      if previous&.upstream
        raise Error.integrity("the existing lock names a package upstream. Initialize a new fork for the Git source.")
      end

      locked = previous&.git_upstream
      locked&.check_mapping!(upstream)
      GitUpstreamCache.open(upstream) do |cache|
        base = locked_base(cache, name, locked, offline)
        cache.retain(base.lock.commit) if base
        next [base, nil] if base && (!refresh || (upstream.fixed? && upstream.pin == base.lock.commit))

        selected = cache.selected(offline: offline)
        next [base, nil] if base && base.lock.tree_hash == selected.lock.tree_hash

        cache.ensure_ancestor(base.lock.commit, selected.lock.commit) if base && !upstream.fixed?
        cache.retain(selected.lock.commit)
        [base, selected]
      end
    end

    def locked_base(cache, name, locked, offline)
      return unless locked

      cache.locked(locked, offline: offline)
    rescue Error => error
      raise Error.integrity(
        "could not verify locked Git base #{locked.commit} for #{name}: #{error.message}. " \
        "Run `pray upstream recover #{name}` to restore the locked base."
      )
    end

    def mapped(upstream, files)
      files.to_h { |path, bytes| ["#{upstream.into}/#{path}", bytes] }
    end

    def local_files(root, paths)
      remaining = ResourceLimits::MAX_ARCHIVE_TOTAL_BYTES
      paths.sort.each_with_object({}) do |path, files|
        status = SourcePath.reject_symlinks!(root, path, "Git fork file")
        next unless status
        raise Error.integrity("Git fork entry #{path} is not a regular file") unless status.file?

        limit = [remaining, ResourceLimits::MAX_ARCHIVE_ENTRY_BYTES].min
        bytes = File.open(File.join(root, path), File::RDONLY | File::NOFOLLOW | File::NONBLOCK) do |file|
          raise Error.integrity("Git fork entry #{path} is not a regular file") unless file.stat.file?

          file.binmode
          file.read(limit + 1) || "".b
        end
        raise Error.integrity("Git fork file #{path} exceeds package limits") if bytes.bytesize > limit

        remaining -= bytes.bytesize
        files[path] = bytes
      end
    rescue Errno::ENOTDIR
      raise Error.integrity("Git fork directory overlaps a local file")
    end

    def apply(project, line_merges: nil)
      project.packages.each do |package|
        changes = package.git_fork_changes
        next unless changes

        (changes.before.keys | changes.after.keys).sort.each do |path|
          Transaction.replace(File.join(package.root, path), changes.before[path], changes.after[path])
        end
        Transaction.replace(changes.spec_path, changes.spec_before, changes.spec_after)
        line_merges[package.declaration.name] = changes.line_merged if line_merges && !changes.line_merged.empty?
      end
    end

    def require_imported!(package)
      return unless package.git_fork_changes

      raise Error.resolution("Run `pray install` to import the Git upstream for #{package.declaration.name} first.")
    end

    def remote_lines(project)
      project.packages.filter_map do |package|
        base = package.git_upstream
        next unless base

        upstream = package.spec.git_upstream
        next if upstream.fixed? && upstream.pin == base.commit

        selected = GitUpstreamCache.open(upstream) { |cache| cache.selected(offline: false) }
        next if base.tree_hash == selected.lock.tree_hash

        "#{package.declaration.name} Git upstream #{base.commit} -> #{selected.lock.commit}"
      end
    end

    def recover(project_root, manifest, lockfile, name, backup)
      path = manifest.packages.find { |entry| entry.name == name }&.path
      raise Error.resolution("#{name} is not a path-owned package") unless path

      root = SourcePath.declared_directory(project_root, path, "package directory")
      spec_file = Resolve.find_prayspec_file(root)
      spec = Pray.parse_package_spec(SourcePath.read(root, File.basename(spec_file), "prayspec").force_encoding(Encoding::UTF_8))
      unless spec.name == name && spec.git_upstream
        raise Error.resolution("#{name} has no Git upstream declaration")
      end

      locked = lockfile.package.find { |entry| entry.name == name }&.git_upstream
      raise Error.resolution("#{name} has no locked Git upstream") unless locked

      begin
        GitUpstreamCache.open(spec.git_upstream) { |cache| cache.recover(locked, backup) }
      rescue Error, SystemCallError => error
        raise Error.integrity("could not recover locked Git base #{locked.commit} for #{name}: #{error.message}")
      end
    end
  end
end
