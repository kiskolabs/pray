# frozen_string_literal: true

require_relative "upstream_text_merge"

module Pray
  module Upstream
    MAX_REPORT_ENTRIES = 20
    MAX_REPORT_BYTES = 8 * 1024

    ContentConflict = Struct.new(:path, :detail) do
      def describe
        printable = UpstreamTextMerge.escape_display_controls(path)
        detail ? "#{printable} (#{detail})" : printable
      end
    end

    module_function

    def identity_path?(path)
      File.extname(path.to_s) == ".prayspec"
    end

    def content_paths(files)
      files.reject { |path| identity_path?(path) }
    end

    def clean_replica?(old_content, local_content)
      local_content == old_content
    end

    def try_merge_content_files(old_content, new_content, local_content)
      merged, conflicts = merge_file_trees(old_content, new_content, local_content)
      [merged, conflicts.map(&:path)]
    end

    def merge_file_trees(old_content, new_content, local_content, line_merged: nil)
      return [new_content.dup, []] if clean_replica?(old_content, local_content)

      merged = {}
      conflicts = []
      (old_content.keys + new_content.keys + local_content.keys).uniq.sort.each do |path|
        old, new, local = old_content[path], new_content[path], local_content[path]
        if local == new || local == old
          merged[path] = new if new
        elsif old == new
          merged[path] = local if local
        else
          bytes, detail = if old && new && local
            UpstreamTextMerge.merge(old, new, local, report_conflict: conflicts.length < MAX_REPORT_ENTRIES)
          end
          if bytes
            line_merged << path if line_merged && bytes != new && bytes != local
            merged[path] = bytes
          else
            conflicts << ContentConflict.new(path, detail)
          end
        end
      end
      [merged, conflicts]
    end

    def merge_content_files(old_content, new_content, local_content)
      merged, conflicts = merge_file_trees(old_content, new_content, local_content)
      return merged if conflicts.empty?

      raise Error.resolution("upstream merge conflict in #{format_fork_entries(conflicts, "conflicts", &:describe)}")
    end

    def format_fork_paths(paths, kind)
      format_fork_entries(paths, kind) { |path| UpstreamTextMerge.escape_display_controls(path) }
    end

    def format_fork_entries(entries, kind)
      shown = []
      bytes = 0
      entries.take(MAX_REPORT_ENTRIES).each do |entry|
        text = yield entry
        bytes += text.bytesize + (shown.empty? ? 0 : 2)
        break if bytes > MAX_REPORT_BYTES

        shown << text
      end
      omitted = entries.length - shown.length
      shown << "#{omitted} additional #{kind} omitted" if omitted.positive?
      shown.join(", ")
    end

    def merge_conflict_message(fork, upstream_name, old_version, new_version, paths)
      "upstream merge conflict in #{fork} while refreshing #{upstream_name} " \
        "#{old_version} to #{new_version}: #{format_fork_entries(paths, "conflicts", &:itself)}. " \
        "Reset those content files to the locked upstream tree, run `pray update --latest`, " \
        "re-apply intentional overlays, then bump the fork version (upstream_merge_conflict)."
    end

    def next_upstream_constraint(current, new_version)
      trimmed = current.to_s.strip
      return current if trimmed == "*" || trimmed.start_with?("~>", "^", ">=", ">", "<=", "<")

      "= #{new_version}"
    end

    def overlay_file_changes(local_content, upstream_content)
      (local_content.keys + upstream_content.keys).uniq.sort.filter_map do |path|
        local = local_content[path]
        upstream = upstream_content[path]
        if local && upstream && local != upstream
          [path, :changed]
        elsif local && upstream.nil?
          [path, :local_only]
        elsif local.nil? && upstream
          [path, :missing]
        end
      end
    end

    def overlay_drift_line(fork, upstream_name, upstream_version, path, change)
      case change
      when :changed
        "#{fork} #{path} differs from #{upstream_name} #{upstream_version}"
      when :local_only
        "#{fork} #{path} local"
      else
        "#{fork} #{path} missing from fork"
      end
    end
  end
end
