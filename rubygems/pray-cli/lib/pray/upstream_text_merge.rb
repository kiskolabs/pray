# frozen_string_literal: true

require "json"
require_relative "upstream_diff"

module Pray
  module UpstreamTextMerge
    MAX_EXCERPT_BYTES = 160

    module_function

    def merge(base_bytes, upstream_bytes, local_bytes, report_conflict: true)
      base, upstream, local = [base_bytes, upstream_bytes, local_bytes].map { |bytes| text_lines(bytes) }
      return [nil, nil] unless base && upstream && local

      upstream_edits = UpstreamDiff.edits(base, upstream)
      local_edits = UpstreamDiff.edits(base, local)
      return [nil, "text merge exceeded its edit budget"] unless upstream_edits && local_edits

      combine_edits(base, upstream, local, upstream_edits, local_edits, report_conflict)
    end

    def combine_edits(base, upstream, local, upstream_edits, local_edits, report_conflict)
      upstream_index = local_index = cursor = 0
      merged = +"".b
      while (upstream_edit = upstream_edits[upstream_index]) && (local_edit = local_edits[local_index])
        if upstream_edit.base == local_edit.base && upstream[upstream_edit.side] == local[local_edit.side]
          cursor = append(merged, base, upstream, upstream_edit, cursor)
          upstream_index += 1
          local_index += 1
        elsif overlap?(upstream_edit.base, local_edit.base)
          detail = describe_conflict(base, upstream, local, upstream_edit, local_edit) if report_conflict
          return [nil, detail]
        elsif ([upstream_edit.base.begin, upstream_edit.base.end] <=> [local_edit.base.begin, local_edit.base.end]).negative?
          cursor = append(merged, base, upstream, upstream_edit, cursor)
          upstream_index += 1
        else
          cursor = append(merged, base, local, local_edit, cursor)
          local_index += 1
        end
      end
      upstream_edits.drop(upstream_index).each { |edit| cursor = append(merged, base, upstream, edit, cursor) }
      local_edits.drop(local_index).each { |edit| cursor = append(merged, base, local, edit, cursor) }
      [merged << base.drop(cursor).join.b, nil]
    end

    def text_lines(bytes)
      text = bytes.dup.force_encoding(Encoding::UTF_8)
      text.lines("\n") if text.valid_encoding? && !text.include?("\0")
    end

    def append(output, base, side, edit, cursor)
      output << base[cursor...edit.base.begin].join.b << side[edit.side].join.b
      edit.base.end
    end

    def overlap?(first, second)
      (first.size.zero? && first == second) || (first.begin < second.end && second.begin < first.end)
    end

    def describe_conflict(base, upstream, local, upstream_edit, local_edit)
      base_range = [upstream_edit.base.begin, local_edit.base.begin].min...[upstream_edit.base.end, local_edit.base.end].max
      "base lines #{describe(base_range)}, upstream lines #{describe(upstream_edit.side)}, local lines #{describe(local_edit.side)}; " \
        "base: #{excerpt(base, base_range)}, upstream: #{excerpt(upstream, upstream_edit.side)}, local: #{excerpt(local, local_edit.side)}"
    end

    def excerpt(lines, range)
      prefix = +"".b
      truncated = false
      range.each do |index|
        line = lines[index]
        remaining = MAX_EXCERPT_BYTES - prefix.bytesize
        prefix << line.byteslice(0, remaining).b
        next if line.bytesize <= remaining

        truncated = true
        break
      end
      prefix.force_encoding(Encoding::UTF_8)
      prefix = prefix.byteslice(0, prefix.bytesize - 1) until prefix.valid_encoding?
      quoted = escape_display_controls(JSON.generate(prefix))
      truncated ? "#{quoted}..." : quoted
    end

    def escape_display_controls(text)
      text.gsub(/[[:cntrl:]\u2028-\u202e\u2066-\u2069]/) { |character| format("\\u%04x", character.ord) }
    end

    def describe(range)
      first = range.begin + 1
      return "before #{first}" if range.size.zero?
      return first.to_s if range.size == 1

      "#{first}-#{range.end}"
    end
  end
end
