# frozen_string_literal: true

module Pray
  module UpstreamDiff
    Edit = Struct.new(:base, :side)
    MAX_DISTANCE = 1024

    module_function

    def edits(base, side)
      prefix = shared_start(base, side)
      suffix = shared_end(base, side, prefix)
      base_end = base.length - suffix
      side_end = side.length - suffix
      return [] if prefix == base_end && prefix == side_end
      return [Edit.new(prefix...base_end, prefix...side_end)] if prefix == base_end || prefix == side_end

      shortest_edits(base[prefix...base_end], side[prefix...side_end], prefix)
    end

    def shared_start(base, side)
      index = 0
      limit = [base.length, side.length].min
      index += 1 while index < limit && base[index] == side[index]
      index
    end

    def shared_end(base, side, prefix)
      count = 0
      limit = [base.length, side.length].min - prefix
      count += 1 while count < limit && base[-1 - count] == side[-1 - count]
      count
    end

    def shortest_edits(base, side, offset)
      # The Myers trace grows with edit distance, including when there are few common lines.
      trace = []
      0.upto([MAX_DISTANCE, base.length + side.length].min) do |distance|
        previous = trace.last
        frontier = Array.new(distance + 1) do |index|
          base_line = previous ? furthest_base(previous, index) : 0
          side_line = base_line - (2 * index - distance)
          while base_line < base.length && side_line < side.length && base[base_line] == side[side_line]
            base_line += 1
            side_line += 1
          end
          return backtrack(trace, base_line, side_line, offset) if base_line == base.length && side_line == side.length

          base_line
        end
        trace << frontier
      end
      nil
    end

    def furthest_base(previous, index)
      insertion?(previous, index) ? previous[index] : previous[index - 1] + 1
    end

    def insertion?(previous, index)
      index.zero? || (index < previous.length && previous[index - 1] < previous[index])
    end

    def backtrack(trace, base, side, offset)
      edits = []
      trace.length.downto(1) do |distance|
        previous = trace[distance - 1]
        index = (base - side + distance) / 2
        insertion = insertion?(previous, index)
        previous_index = insertion ? index : index - 1
        base = previous[previous_index]
        side = base - (2 * previous_index - distance + 1)
        base_start = base + offset
        side_start = side + offset
        base_end = base_start + (insertion ? 0 : 1)
        side_end = side_start + (insertion ? 1 : 0)
        next_edit = edits.last
        if next_edit && next_edit.base.begin == base_end && next_edit.side.begin == side_end
          next_edit.base = base_start...next_edit.base.end
          next_edit.side = side_start...next_edit.side.end
        else
          edits << Edit.new(base_start...base_end, side_start...side_end)
        end
      end
      edits.reverse!
    end
  end
end
