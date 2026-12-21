# frozen_string_literal: true

require_relative "frequency"

module Pray
  module Analysis
    MODULES = %w[words sentences diversity phrases duplicates keywords].freeze
    DEFAULTS = {
      "modules" => MODULES, "top" => 20, "window" => 100, "long_sentence" => 30, "ngram" => 2,
      "numbers" => false, "case_sensitive" => false, "redact" => false, "stop_words" => []
    }.freeze

    module_function

    def invalid!
      raise Error.usage("invalid analysis configuration")
    end

    def strings?(values)
      values.is_a?(Array) && values.all?(String)
    end

    def selection?(values)
      strings?(values) && !values.empty? && values.uniq == values
    end

    def settings(raw, frequency: false)
      invalid! if raw && !raw.valid_encoding?
      config = raw ? JSON.parse(raw) : {}
      invalid! unless config.is_a?(Hash)
      cases = extract_cases(config)
      invalid! unless (config.keys - DEFAULTS.keys - ["frequency"]).empty?
      options = DEFAULTS.merge(config)
      validate(options)
      options["frequency"] = Frequency.options(options) if frequency || options.key?("frequency")
      [options, cases]
    rescue JSON::ParserError
      invalid!
    end

    def extract_cases(config)
      invalid! if config.key?("cases") && (!config["cases"].is_a?(Array) || config["cases"].empty?)
      cases = config.delete("cases") { [] }
      invalid! if cases.size > 32
      cases.each { |item| check_case(item) }
      invalid! if cases.map { |item| item["name"] }.uniq.size != cases.size
      cases
    end

    def validate(options)
      invalid! unless selection?(options["modules"]) && (options["modules"] - MODULES).empty?
      invalid! unless strings?(options["stop_words"])
      {"top" => 1..100, "ngram" => 2..5, "window" => 1..10_000, "long_sentence" => 1..10_000}.each do |key, range|
        invalid! unless options[key].is_a?(Integer) && range.cover?(options[key])
      end
      %w[case_sensitive numbers redact].each { |key| invalid! unless [true, false].include?(options[key]) }
    end

    def check_case(item)
      invalid! unless item.is_a?(Hash) && (item.keys - %w[name binds exports]).empty?
      name = item["name"]
      invalid! unless name.is_a?(String) && name.bytesize <= 64 && Substitute.pray_symbol_key?(name)
      invalid! if item.key?("exports") && !selection?(item["exports"])
      binds = item.fetch("binds", {})
      invalid! unless binds.is_a?(Hash) && binds.all? { |key, value| Substitute.pray_symbol_key?(key) && Inputs.argument?(value) }
    end
  end
end
