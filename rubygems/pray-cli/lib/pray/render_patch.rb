# frozen_string_literal: true

module Pray
  module RenderPatch
    module_function

    def patch_rendered_content(existing, fresh, retired = {})
      fresh_segments = split_segments(fresh)
      fresh_managed = managed_id_set(fresh_segments)
      original = split_segments(existing)
      existing_segments = drop_unchanged_retired(original, fresh_managed, retired)
      existing_ids = managed_id_set(existing_segments)
      slots = fresh_segments.each_index.select { |i| existing_ids.key?(fresh_segments[i][:id]) }
      if slots.empty?
        return replace_layout(fresh, existing_segments, original, fresh_segments.first&.[](:text))
      end

      slots[-1] = fresh_segments.rindex { |segment| segment[:id] }
      keep_header = slots.size == fresh_managed.size || existing.start_with?(fresh_segments.first[:text])
      fill_slots(existing_segments, fresh_segments, fresh_managed, slots, keep_header) || existing
    end

    def fill_slots(existing, fresh, managed, slots, keep_header)
      output = +""
      cursor = 0
      existing.each_with_index do |segment, index|
        unless managed.key?(segment[:id])
          output << segment[:text]
          next
        end

        last = slots.shift
        return nil unless last

        keep_gap = cursor.zero? ? keep_header : !managed.key?(existing[index - 1][:id])
        cursor += 1 if keep_gap && fresh[cursor][:kind] == :text
        fresh[cursor..last].each { |part| output << part[:text] }
        cursor = last + 1
      end
      output
    end

    def drop_unchanged_retired(segments, fresh_managed, retired)
      segments.reject do |segment|
        next false unless segment[:kind] == :managed
        next false if fresh_managed.key?(segment[:id])

        expected = retired[segment[:id]]
        expected && Hashing.checksum_managed_span_content(segment[:body]) == expected
      end
    end

    def replace_layout(fresh, segments, original, header)
      first = original.index { |segment| segment[:kind] == :managed }
      return fresh unless first

      parts = segments.map { |segment| segment[:text] }
      fresh = fresh.delete_prefix(header) if header && first.positive? && parts.first&.start_with?(header)
      parts.insert(first, fresh).join
    end

    def managed_id_set(segments)
      segments.filter_map { |segment| segment[:id] if segment[:kind] == :managed }.to_h { |id| [id, true] }
    end

    def relocate_managed_spans(content, spans)
      positions = marker_positions(lines_of(content))
      spans.map do |span|
        position = positions[span.id]
        next span unless position

        span.dup.tap do |relocated|
          relocated.open_line = position[0]
          relocated.close_line = position[1]
        end
      end
    end

    def split_segments(content)
      lines = content.lines
      segments = []
      text = +""
      index = 0
      while index < lines.length
        identifier = marker_id(lines[index])
        close = find_closing_marker(lines, index + 1, identifier) if identifier
        if identifier && close
          segments << {kind: :text, text: text} unless text.empty?
          text = +""
          segments << {kind: :managed, id: identifier, text: lines[index..close].join, body: lines[(index + 1)...close].join}
          index = close + 1
        else
          text << lines[index]
          index += 1
        end
      end
      segments << {kind: :text, text: text} unless text.empty?
      segments
    end

    def lines_of(content)
      content.lines(chomp: true)
    end

    def find_closing_marker(lines, start, identifier)
      (start...lines.length).find { |index| marker_id(lines[index]) == identifier }
    end

    def marker_positions(lines)
      positions = {}
      active = nil
      lines.each_with_index do |line, index|
        identifier = marker_id(line)
        next unless identifier&.match?(/\A[a-z0-9]+\z/)

        if active.nil?
          active = [identifier, index + 1]
        elsif active[0] == identifier
          positions[identifier] = [active[1], index + 1]
          active = nil
        end
      end
      positions
    end

    def marker_id(line)
      match = line.strip.match(/\A<!-- pray:(.+) -->\z/)
      identifier = match && match[1]
      identifier unless identifier == "0 ignore-comments"
    end
  end
end
