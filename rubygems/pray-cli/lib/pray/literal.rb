# frozen_string_literal: true

module Pray
  module Literal
    LiteralValue = Struct.new(:kind, :value) do
      def string? = kind == :string || kind == :symbol
      def as_string = string? ? value : nil
      def as_bool = (kind == :bool) ? value : nil
      def as_integer = (kind == :integer) ? value : nil
      def as_array = (kind == :array) ? value : nil
      def as_map = (kind == :map) ? value : nil
    end

    module_function

    def split_top_level(input, separator)
      output = []
      start = 0
      depth = 0
      quote = nil
      escaped = false

      input.each_char.with_index do |character, index|
        if quote
          if escaped
            escaped = false
          elsif character == "\\"
            escaped = true
          elsif character == quote
            quote = nil
          end
          next
        end

        case character
        when '"', "'"
          quote = character
        when "[", "{", "("
          depth += 1
        when "]", "}", ")"
          depth -= 1
        else
          if character == separator && depth.zero?
            segment = input[start...index].strip
            output << segment unless segment.empty?
            start = index + 1
          end
        end
      end

      tail = input[start..].strip
      output << tail unless tail.empty?
      output
    end

    def find_top_level(input, token)
      return nil unless input.include?(token)
      depth = 0
      quote = nil
      escaped = false
      index = 0

      while index < input.length
        character = input[index]
        if quote
          if escaped
            escaped = false
          elsif character == "\\"
            escaped = true
          elsif character == quote
            quote = nil
          end
          index += 1
          next
        end

        case character
        when '"', "'"
          quote = character
        when "[", "{", "("
          depth += 1
        when "]", "}", ")"
          depth -= 1
        else
          return index if depth.zero? && input[index, token.length] == token
        end
        index += 1
      end
      nil
    end

    def is_balanced?(input)
      depth = 0
      quote = nil
      escaped = false

      # Literal ASCII bytes avoid per-character conversions.
      input.each_byte do |character|
        if quote
          if escaped
            escaped = false
          elsif character == 92 # backslash
            escaped = true
          elsif character == quote
            quote = nil
          end
        else
          case character
          when 34, 39 then quote = character # " and '
          when 91, 123, 40 then depth += 1 # [ { (
          when 93, 125, 41 then depth -= 1 # ] } )
          end
        end
      end

      depth.zero? && quote.nil?
    end

    def parse_literal(input)
      parser = Parser.new(input)
      value = parser.parse_value
      parser.skip_whitespace
      unless parser.finished?
        raise Error.parse("literal", "unexpected trailing input near #{parser.remaining.inspect}")
      end
      value
    end

    def parse_literal_map(input)
      value = parse_literal(input)
      raise Error.parse("literal", "expected map literal, found #{value.inspect}") unless value.kind == :map

      value.value
    end

    def parse_literal_array(input)
      value = parse_literal(input)
      raise Error.parse("literal", "expected array literal, found #{value.inspect}") unless value.kind == :array

      value.value
    end

    def prepare_parser_lines(text)
      text.lines.map { |line| prepare_parser_line(line) }
    end

    def prepare_parser_line(line)
      strip_line_comment(line).rstrip
    end

    def strip_line_comment(line)
      return line unless line.include?("#")
      quote = nil
      escaped = false
      line.each_char.with_index do |character, index|
        if quote
          if escaped
            escaped = false
          elsif character == "\\"
            escaped = true
          elsif character == quote
            quote = nil
          end
          next
        end

        case character
        when '"', "'"
          quote = character
        when "#"
          return line[0...index]
        end
      end
      line
    end
  end
end

require_relative "literal_parser"
