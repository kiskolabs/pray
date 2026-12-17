# frozen_string_literal: true

module Pray
  module UpdateDiff
    ABSENT = "/dev/null" # rubocop:disable Style/FileNull
    LIMIT = 64 * 1024

    module_function

    def display(project)
      output = +""
      offsets = []
      omitted = 0
      project.packages.each do |package|
        changes = package.git_fork_changes
        next unless changes

        UpdatePreview.actions(changes, display: true).each do |change|
          next if change["action"] == "kept"

          path = change["path"]
          diff = file_diff(path, change["action"], changes.before[path], changes.after[path], LIMIT - output.bytesize) if offsets.size < 20
          if offsets.size < 20 && diff && output.bytesize + diff.bytesize <= LIMIT
            offsets << output.bytesize
            output << diff
          else
            omitted += 1
          end
        end
      end
      while omitted.positive?
        note = "#{omitted} file diffs omitted\n"
        return output << note if output.bytesize + note.bytesize <= LIMIT

        output = output.byteslice(0, offsets.pop)
        omitted += 1
      end
      output
    end

    def file_diff(path, action, before, after, budget)
      path = UpstreamTextMerge.escape_display_controls(path)
      texts = [before, after].map { |bytes| bytes.to_s.dup.force_encoding(Encoding::UTF_8) }
      if texts.any? { |text| !text.valid_encoding? || text.include?("\0") }
        return "Binary file #{path}: #{action}\n"
      end
      # RFC 0125 uses this literal even on hosts with a different null device.
      output = "--- #{before ? "a/#{path}" : ABSENT}\n+++ #{after ? "b/#{path}" : ABSENT}\n"
      offset = (texts.any? { |text| text.bytesize > LIMIT }) ? trim_context(texts) : 0
      left, right = texts.map { |text| (text.bytesize <= LIMIT) ? text.lines : text.each_line.take(LIMIT + 1) }
      return if left.length > LIMIT || right.length > LIMIT

      append_edits(output, left, right, budget, offset)
    end

    def trim_context(texts)
      left, right = texts
      limit = [left.bytesize, right.bytesize].min
      index = start = offset = 0
      while index < limit && left.getbyte(index) == right.getbyte(index)
        index += 1
        next unless left.getbyte(index - 1) == 10

        start = index
        offset += 1
      end
      count = suffix = 0
      while count < limit - start && left.getbyte(-count - 1) == right.getbyte(-count - 1)
        count += 1
        if texts.all? { |text| text.bytesize == count || text.getbyte(-count - 1) == 10 }
          suffix = count
        end
      end
      texts.map! { |text| text.byteslice(start, text.bytesize - start - suffix) }
      offset
    end

    def append_edits(output, left, right, budget, offset)
      edits = UpstreamDiff.edits(left, right) unless left.size <= 1 && right.size <= 1
      edits = [UpstreamDiff::Edit.new(0...left.size, 0...right.size)] if !edits || edits.empty?
      edits.each do |edit|
        output << "@@ -#{range_label(edit.base, offset)} +#{range_label(edit.side, offset)} @@\n"
        [["-", left, edit.base], ["+", right, edit.side]].each do |sign, lines, range|
          range.each do |index|
            line = lines[index]
            return nil if output.bytesize + line.bytesize > budget

            output << sign << UpstreamTextMerge.escape_display_controls(line.delete_suffix("\n")) << "\n"
            output << "\\ No newline at end of file\n" unless line.end_with?("\n")
          end
        end
      end
      output
    end

    def range_label(range, offset)
      "#{offset + range.begin + (range.size.zero? ? 0 : 1)},#{range.size}"
    end
  end
end
