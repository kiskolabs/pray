# frozen_string_literal: true

module Pray
  module Substitute
    PLACEHOLDER_PREFIX = "((pray:"
    PLACEHOLDER_SUFFIX = "))"

    module_function

    def pray_symbol_key?(key)
      return false if key.nil? || key.empty?

      key.match?(/\A[A-Za-z0-9._\/-]+\z/)
    end

    def substitute_pray_symbols(text, symbols)
      lookup = symbols.is_a?(Hash) ? symbols : symbols.to_h
      expand(text) do |key|
        lookup[key] || raise(Error.render("unknown pray symbol `#{key}`; declare it in `pray do ... end`"))
      end
    end

    def expand(text)
      text.gsub(/\(\((literal:)?pray:(?:([A-Za-z0-9._\/-]+)\)\))?/) do
        literal, key = Regexp.last_match.captures
        raise Error.render("invalid or unclosed ((pray:...) placeholder") unless key

        literal ? "((pray:#{key}))" : yield(key)
      end
    end
  end
end
