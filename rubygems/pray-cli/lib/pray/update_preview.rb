# frozen_string_literal: true

require "digest"
require "json"

module Pray
  module UpdatePreview
    module_function

    def canonical_json(plan)
      packages = plan.fetch("packages").sort_by do |item|
        [item.fetch("name").b, item["source"] ? 1 : 0, item["source"].to_s.b]
      end.map do |item|
        item.merge("paths" => item.fetch("paths").sort_by { |change| change.fetch("path").b })
      end
      JSON.generate(ordered(plan.merge("packages" => packages)))
    end

    def ordered(value)
      return value.slice("action", "after", "base", "before", "path", "upstream") if value.is_a?(Hash) && value.key?("action")

      case value
      when Hash then value.sort.to_h.transform_values { |entry| ordered(entry) }
      when Array then value.map { |entry| ordered(entry) }
      else value
      end
    end

    def id(plan)
      Digest::SHA256.hexdigest(canonical_json(plan))[0, 24]
    end

    def hash_bytes(bytes)
      Digest::SHA256.hexdigest(bytes) if bytes
    end

    def pin(entry, constraint)
      return unless entry

      git = entry.git_upstream
      selected = git || entry.upstream || entry
      {
        "constraint" => git ? nil : constraint, "version" => git ? nil : selected.version,
        "commit" => git&.commit, "tree" => selected.tree_hash.delete_prefix("sha256:"),
        "artifact" => git ? nil : selected.artifact_hash.delete_prefix("sha256:")
      }
    end

    def actions(changes, display: false)
      return [] unless changes

      lines = changes.line_merged.to_set
      (changes.base.keys | changes.upstream.keys | changes.before.keys).sort.map do |path|
        before = changes.before[path]
        after = changes.after[path]
        action = if before == after
          "kept"
        elsif !after
          "deleted"
        elsif lines.include?(path)
          "line-merged"
        else
          "replaced"
        end
        next {"path" => path, "action" => action} if display
        local_hash = hash_bytes(before)
        result_hash = hash_bytes(after)
        {
          "path" => path, "action" => action,
          "base" => ((changes.base[path] == before) ? local_hash : hash_bytes(changes.base[path])),
          "upstream" => ((changes.upstream[path] == after) ? result_hash : hash_bytes(changes.upstream[path])),
          "before" => local_hash, "after" => result_hash
        }
      end
    end

    def previous_constraint(package, original)
      declaration = package.declaration
      Pray.parse_package_spec(package.spec_before).upstream&.constraint ||
        original.packages.find { |entry| entry.name == declaration.name }&.constraint || declaration.constraint
    end

    def package_index(lockfile)
      return {} unless lockfile

      lockfile.package.to_h { |entry| [[entry.name, entry.source], entry] }
    end

    def project_plan(project, updated, selected, before, after, lock)
      original = Pray.parse_manifest(before)
      old_entries = package_index(project.previous_lockfile)
      new_entries = package_index(updated)
      packages = project.packages.filter_map do |package|
        declaration = package.declaration
        name = declaration.name
        changes = package.git_fork_changes

        key = [name, declaration.source]
        previous = old_entries[key]
        current = new_entries[key]
        next if selected && name != selected && !changes && previous&.version == current&.version

        old_constraint = previous_constraint(package, original)
        {
          "name" => name, "source" => package.upstream&.source || declaration.source,
          "from" => pin(previous, old_constraint),
          "to" => pin(current, package.spec.upstream&.constraint || declaration.constraint),
          "spec_before" => hash_bytes(package.spec_before), "spec_after" => hash_bytes(changes&.spec_after || package.spec_before),
          "paths" => actions(changes)
        }
      end
      {"version" => 1, "manifest_before" => hash_bytes(before), "manifest_after" => hash_bytes(after),
       "lock_before" => hash_bytes(lock), "packages" => packages}
    end

    def verify_local(project, applied: false)
      project.packages.each do |package|
        next unless package.declaration.path

        root = package.root
        spec = SourcePath.read(root, File.basename(Resolve.find_prayspec_file(root)), "prayspec")
        changes = package.git_fork_changes
        current = if changes
          paths = changes.base.keys | changes.upstream.keys | changes.before.keys
          GitFork.local_files(root, paths) == (applied ? changes.after : changes.before)
        else
          PackageSpec.tree_hash_from_file_bytes(Resolve.load_package_file_bytes(root, package.spec)) == package.tree_hash
        end
        expected = (applied && changes) ? changes.spec_after : package.spec_before.b
        unless current && spec.b == expected
          raise Error.integrity("#{package.declaration.name} changed. Run `pray plan` again.")
        end
      end
    end
  end
end
