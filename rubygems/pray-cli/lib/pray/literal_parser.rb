# frozen_string_literal: true

module Pray
  module Literal
    class Parser
      def initialize(input)
        @input = input
        @cursor = 0
      end

      def finished? = @cursor >= @input.length
      def remaining = @input[@cursor..]

      def skip_whitespace
        while (character = peek) && character.match?(/\s/)
          @cursor += 1
        end
      end

      def peek = @input[@cursor]

      def next_character
        character = peek
        @cursor += 1 if character
        character
      end

      def parse_value
        skip_whitespace
        case peek
        when '"', "'"
          parse_string
        when ":"
          parse_symbol
        when "["
          parse_array
        when "{"
          parse_map
        when "-", "0".."9"
          parse_integer_or_identifier
        when nil
          raise Error.parse("literal", "unexpected end of input")
        else
          parse_identifier
        end
      end

      def parse_string
        quote = next_character
        boundary = @input.index(((quote == '"') ? /["\\]/ : /['\\]/), @cursor)
        if boundary && @input[boundary] == quote
          value = @input[@cursor...boundary]
          @cursor = boundary + 1
          return LiteralValue.new(kind: :string, value: value)
        end
        output = +""
        escaped = false
        while (character = next_character)
          if escaped
            output << case character
            when "n" then "\n"
            when "r" then "\r"
            when "t" then "\t"
            when "\\" then "\\"
            when "\"", "'" then character
            else character
            end
            escaped = false
            next
          end
          if character == "\\"
            escaped = true
            next
          end
          if character == quote
            return LiteralValue.new(kind: :string, value: output)
          end
          output << character
        end
        raise Error.parse("literal", "unterminated string literal")
      end

      def parse_symbol
        next_character
        output = +""
        while (character = peek) && character.match?(%r{[[:alnum:]_\-.\\/]})
          output << character
          next_character
        end
        raise Error.parse("literal", "empty symbol") if output.empty?

        LiteralValue.new(kind: :symbol, value: output)
      end

      def parse_array
        next_character
        values = []
        loop do
          skip_whitespace
          break if peek == "]" && next_character

          values << parse_value
          skip_whitespace
          case peek
          when ","
            next_character
          when "]"
            next_character
            break
          else
            raise Error.parse("literal", "expected ',' or ']'")
          end
        end
        LiteralValue.new(kind: :array, value: values)
      end

      def parse_map
        next_character
        entries = {}
        loop do
          skip_whitespace
          break if peek == "}" && next_character

          key = parse_map_key
          skip_whitespace
          if @input[@cursor, 2] == "=>"
            @cursor += 2
          elsif peek == ":"
            next_character
          else
            raise Error.parse("literal", "expected ':' or '=>' after map key")
          end
          raise Error.parse("literal", "duplicate field #{key}") if entries.key?(key)
          entries[key] = parse_value
          skip_whitespace
          case peek
          when ","
            next_character
          when "}"
            next_character
            break
          else
            raise Error.parse("literal", "expected ',' or '}'")
          end
        end
        LiteralValue.new(kind: :map, value: entries)
      end

      def parse_map_key
        skip_whitespace
        case peek
        when '"', "'"
          value = parse_string
          value.value
        when ":"
          parse_symbol.value
        when "a".."z", "A".."Z", "_"
          parse_identifier_name
        else
          raise Error.parse("literal", "invalid map key")
        end
      end

      def parse_integer_or_identifier
        start = @cursor
        next_character if peek == "-"
        while peek&.match?(/[0-9_]/)
          next_character
        end
        if peek == "."
          return parse_identifier_from(start)
        end
        text = @input[start...@cursor].delete("_")
        LiteralValue.new(kind: :integer, value: Integer(text))
      rescue ArgumentError => error
        raise Error.parse("literal", error.message)
      end

      def parse_identifier
        identifier = parse_identifier_name
        case identifier
        when "true" then LiteralValue.new(kind: :bool, value: true)
        when "false" then LiteralValue.new(kind: :bool, value: false)
        when "nil" then LiteralValue.new(kind: :null, value: nil)
        else LiteralValue.new(kind: :string, value: identifier)
        end
      end

      def parse_identifier_name
        match = %r{\G[[:alpha:]_][[:alnum:]_\-.\\/]*}.match(@input, @cursor)
        raise Error.parse("literal", "expected identifier") unless match

        @cursor = match.end(0)
        match[0]
      end

      def parse_identifier_from(start)
        while peek && (identifier_continue?(peek) || peek == ".")
          next_character
        end
        LiteralValue.new(kind: :string, value: @input[start...@cursor])
      end

      def identifier_continue?(character)
        character.match?(%r{[[:alnum:]_\-.\\/]})
      end
    end
  end
end
