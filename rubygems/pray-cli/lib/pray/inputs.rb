# frozen_string_literal: true

require_relative "input_pattern"

module Pray
  module Inputs
    module_function

    NAME = /\A[A-Za-z_][A-Za-z0-9_]*\z/
    BUILTINS = %w[String Boolean Int Email Url].freeze

    def data(literal)
      case literal.kind
      when :array then literal.value.map { |value| data(value) }
      when :map then literal.value.transform_values { |value| data(value) }
      else literal.value
      end
    end

    def argument?(value)
      (value.is_a?(Array) ? value : [value]).all? do |item|
        item.is_a?(String) || [true, false].include?(item) || (item.is_a?(Integer) && item.bit_length <= 31)
      end
    end

    def scalar_type?(types, name)
      types.key?(name) ? types[name].is_a?(Hash) && types[name]["kind"] != "list" : BUILTINS.include?(name)
    end

    def fields?(definition, *names)
      definition.is_a?(Hash) && (definition.keys - names - ["summary"]).empty? &&
        definition.fetch("summary", "").is_a?(String)
    end

    def valid_type?(types, name, definition)
      return false unless NAME.match?(name) && !%w[String Int Boolean].include?(name) && definition.is_a?(Hash)

      case definition["kind"]
      when "enum"
        values = definition["values"]
        fields?(definition, "kind", "values") && values.is_a?(Array) && !values.empty? &&
          values.uniq == values && values.all? { |item| item.is_a?(String) && NAME.match?(item) }
      when "list"
        fields?(definition, "kind", "of", "join") && definition.fetch("join", "").is_a?(String) &&
          scalar_type?(types, definition["of"])
      when "scalar"
        valid_scalar?(definition)
      end
    end

    def element(type)
      type[/\A\[([A-Za-z_][A-Za-z0-9_]*)!?\]\z/, 1] if type.is_a?(String)
    end

    def validate(spec)
      types = spec.types || {}
      types.each do |name, definition|
        raise Error.parse("prayspec", "#{spec.name} invalid type #{name}") unless valid_type?(types, name, definition)
      end
      (spec.inputs || {}).each do |key, input|
        validate_input(spec, types, key, input)
      end
      spec.exports.each do |name, export|
        keys = export.inputs
        next unless keys || spec.inputs || spec.types
        next if (spec.inputs || spec.types) && keys && keys.uniq == keys && (keys - (spec.inputs || {}).keys).empty?

        raise Error.parse("prayspec", "#{spec.name} invalid inputs for export #{name}")
      end
    end

    def base(type, value)
      case type
      when "Boolean" then value.to_s if [true, false].include?(value)
      when "Int" then value.to_s if value.is_a?(Integer)
      when "String" then value if value.is_a?(String)
      when "Email" then value if value.is_a?(String) && value.ascii_only? && value.match?(/\A[!-?A-~]+@[!-?A-~]+\z/)
      when "Url" then value if value.is_a?(String) && value.match?(%r{\Ahttps?://(?![/?#])[!-~]+\z})
      end
    end

    def scalar(types, type, value)
      definition = types[type]
      return base(type, value) unless definition
      return definition["values"].include?(value) ? value : nil if definition["kind"] == "enum"

      text = base(definition["base"], value)
      return unless text&.length&.between?(definition.fetch("min_length", 0), definition.fetch("max_length", 2**31 - 1))
      return if definition["pattern"] && !InputPattern.matches?(definition["pattern"], text)

      text
    end

    def render(types, type, value)
      return unless argument?(value)

      item = element(type) || types.dig(type, "of")
      return scalar(types, type, value) unless item
      return unless value.is_a?(Array)

      parts = value.map { |entry| scalar(types, item, entry) }
      return if parts.any?(&:nil?)

      separator = types.dig(type, "join")
      return JSON.generate(value) unless separator
      return if separator.bytesize * [parts.size - 1, 0].max + parts.sum(&:bytesize) > 8 * 1024 * 1024

      parts.join(separator)
    end

    def valid_scalar?(definition)
      bounds = [definition.fetch("min_length", 0), definition.fetch("max_length", 2**31 - 1)]
      fields?(definition, "kind", "base", "pattern", "min_length", "max_length") &&
        BUILTINS.include?(definition["base"]) &&
        bounds.all? { |n| n.is_a?(Integer) && n >= 0 && n.bit_length <= 31 } && bounds.first <= bounds.last &&
        (!definition.key?("pattern") || InputPattern.compile(definition["pattern"]))
    end

    def validate_input(spec, types, key, input)
      unless Substitute.pray_symbol_key?(key) && fields?(input, "type", "default", "required") &&
          [false, true].include?(input.fetch("required", false))
        raise Error.parse("prayspec", "#{spec.name} invalid input #{key}")
      end
      type = input.fetch("type", "String")
      item = element(type)
      unless item ? scalar_type?(types, item) : types.key?(type) || BUILTINS.include?(type)
        raise Error.parse("prayspec", "#{spec.name} invalid input #{key} type #{type}")
      end
      if input.key?("default") && !render(types, type, input["default"])
        raise Error.render("#{spec.name} invalid default for #{key}, expected #{type}")
      end
    end
  end
end
