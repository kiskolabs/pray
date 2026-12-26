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

    module Statements
      def next_raw_statement
        while @cursor < @lines.length
          statement = @lines[@cursor].strip
          @cursor += 1
          next if statement.empty?

          while !statement.end_with?(" do") && statement != "end" && @cursor < @lines.length &&
              (statement.end_with?(",") || !Literal.is_balanced?(statement))
            next_line = @lines[@cursor].strip
            @cursor += 1
            statement = "#{statement} #{next_line}" unless next_line.empty?
          end
          return statement
        end
        nil
      end
    end

    module_function

    def split_top_level(input, separator)
      output = []
      start = 0
      each_top_level(input, separator) do |index|
        segment = input[start...index].strip
        output << segment unless segment.empty?
        start = index + separator.length
      end
      tail = input[start..].strip
      output << tail unless tail.empty?
      output
    end

    def find_top_level(input, token)
      each_top_level(input, token) { |index| return index }
      nil
    end

    def each_top_level(input, token)
      return if token.empty? || !input.include?(token)

      depth = 0
      quote = nil
      escaped = false
      first = token.ord
      # Callers slice by character offset, including after non-ASCII text.
      input.each_codepoint.with_index do |character, index|
        if quote
          if escaped
            escaped = false
          elsif character == 92 # backslash
            escaped = true
          elsif character == quote
            quote = nil
          end
          next
        end

        yield index if depth.zero? && character == first && input[index, token.length] == token
        case character
        when 34, 39 then quote = character # double or single quote
        when 91, 123, 40 then depth += 1
        when 93, 125, 41 then depth -= 1
        end
      end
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
      if (match = /\A(?:"([^"\\]*)"|'([^'\\]*)')\z/.match(input))
        return LiteralValue.new(kind: :string, value: match[1] || match[2])
      end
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
