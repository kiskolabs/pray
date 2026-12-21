# frozen_string_literal: true

module Pray
  module InputPattern
    module_function

    def compile(pattern)
      return unless pattern.is_a?(String) && pattern.match?(/\A[ -~]{1,256}\z/)

      chars = pattern.delete_prefix("^").delete_suffix("$").chars
      atoms = []
      until chars.empty?
        first = chars.shift
        return if "\\(){}|^$]+*?".include?(first)

        inverse = first == "."
        mask = inverse ? 0 : 1 << first.ord
        if first == "["
          mask, inverse = character_class(chars)
          return unless mask
        end
        suffix = chars.shift if %w[+ * ?].include?(chars.first)
        atoms << [mask, inverse, %w[* ?].include?(suffix), %w[* +].include?(suffix)]
        suffix = nil
      end
      atoms unless atoms.empty?
    end

    def matches?(pattern, text)
      atoms = compile(pattern)
      return false unless atoms

      states = [true]
      atoms.each { |_, _, optional, _| states << (states.last && optional) }
      text.each_codepoint do |code|
        before = states[0]
        states[0] = false
        atoms.each_with_index do |(mask, inverse, optional, repeat), index|
          hit = inverse != (code < 128 && mask[code] == 1)
          old = states[index + 1]
          states[index + 1] = (optional && states[index]) || (hit && (before || (repeat && old)))
          before = old
        end
      end
      states.last
    end

    def character_class(chars)
      inverse = chars.first == "^"
      chars.shift if inverse
      mask = 0
      until chars.empty? || chars.first == "]"
        start = chars.shift
        return if ["[", "\\"].include?(start)

        last = start
        if chars.first == "-"
          chars.shift
          last = chars.shift
          return if !last || last < start || ["[", "]", "\\"].include?(last)
        end
        start.ord.upto(last.ord) { |code| mask |= 1 << code }
      end
      return if mask.zero? || chars.shift != "]"

      [mask, inverse]
    end
  end
end
