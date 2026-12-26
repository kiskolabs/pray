# frozen_string_literal: true

require "perfect_toml"
require "fileutils"
require_relative "ed25519"
require_relative "trust_home"

module Pray
  TrustRule = Struct.new(
    :match_prefix, :allow, :require_signed_commit, :require_signed_packages,
    :allowed_signing_keys, :allowed_host_keys, :allowed_publishers
  ) do
    def initialize(
      match_prefix: nil, allow: true, require_signed_commit: false, require_signed_packages: false,
      allowed_signing_keys: [], allowed_host_keys: [], allowed_publishers: []
    )
      super
    end
  end

  TrustPolicy = Struct.new(:default_rule, :rules) do
    def initialize(default_rule: TrustRule.new, rules: [])
      super
    end
  end

  CompromisedKeyEntry = Struct.new(:key, :reason, :reference, :reported_at, keyword_init: true)

  module Trust
    module_function

    def trust_home
      path = ENV["PRAY_HOME"]
      (path && !path.strip.empty?) ? path : TrustHome.persistent_home
    end

    def trust_policy_path(home = trust_home)
      File.join(home, "trust.toml")
    end

    def load_policy(home = trust_home)
      path = trust_policy_path(home)
      return nil unless TrustHome.policy_file?(path)

      parse_policy(PerfectTOML.parse(File.read(path, encoding: "UTF-8")))
    rescue PerfectTOML::ParseError
      raise Error.parse("trust policy", "invalid TOML in trust.toml")
    end

    def load_policy_or_default(home = trust_home)
      load_policy(home) || TrustPolicy.new
    end

    def save_policy(policy, home = trust_home)
      validate_policy!(policy)
      path = trust_policy_path(home)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, "#{format_policy(policy)}\n")
    end

    def parse_policy(data)
      unless (data.keys - %w[default rules]).empty? && data.fetch("rules", []).is_a?(Array)
        raise Error.parse("trust policy", "expected [default] and [[rules]]")
      end

      policy = TrustPolicy.new(
        default_rule: parse_rule(data.fetch("default", {})),
        rules: data.fetch("rules", []).map { |entry| parse_rule(entry) }
      )
      validate_policy!(policy)
      policy
    end

    def parse_rule(data)
      unless data.is_a?(Hash) && (data.keys - TrustRule.members.map(&:to_s)).empty?
        raise Error.parse("trust policy", "unknown field or invalid rule")
      end

      TrustRule.new(**data.transform_keys(&:to_sym))
    end

    def validate_policy!(policy)
      raise Error.parse("trust policy", "match_prefix belongs in [[rules]]") unless policy.default_rule.match_prefix.nil?

      prefixes = policy.rules.map(&:match_prefix)
      unless prefixes.all? { |s| s.is_a?(String) && !s.strip.empty? } && prefixes.uniq.size == prefixes.size
        raise Error.parse("trust policy", "each rule needs a unique nonempty match_prefix")
      end

      [policy.default_rule, *policy.rules].each { |rule| validate_rule!(rule) }
    end

    def validate_rule!(rule)
      [rule.allow, rule.require_signed_packages, rule.require_signed_commit].each do |flag|
        raise Error.parse("trust policy", "expected boolean") unless [true, false].include?(flag)
      end
      [rule.allowed_signing_keys, rule.allowed_host_keys, rule.allowed_publishers].each do |keys|
        next if keys.is_a?(Array) && keys.all? { |key| key.is_a?(String) && !key.strip.empty? }

        raise Error.parse("trust policy", "expected an array of nonempty keys")
      end
    end

    def best_rule(policy, source_url)
      selected = nil
      selected_length = 0
      policy.rules.each do |rule|
        prefix = rule.match_prefix
        next if prefix.nil? || prefix.empty?
        next unless source_url.start_with?(prefix)
        next unless prefix.length > selected_length

        selected = rule
        selected_length = prefix.length
      end
      selected || policy.default_rule
    end

    def mutable_rule_for_match_prefix!(policy, match_prefix)
      existing = policy.rules.find { |rule| rule.match_prefix == match_prefix }
      return existing if existing

      rule = best_rule(policy, match_prefix).dup
      rule.match_prefix = match_prefix
      rule.allowed_signing_keys = rule.allowed_signing_keys.dup
      rule.allowed_host_keys = rule.allowed_host_keys.dup
      rule.allowed_publishers = rule.allowed_publishers.dup
      policy.rules << rule
      rule
    end

    def normalize_key(value)
      value.strip.upcase
    end

    def fingerprint_matches?(allowed, candidate)
      normalize_key(allowed) == candidate || candidate.end_with?(normalize_key(allowed))
    end

    def prepare_source_host_keys(sources)
      ssh_sources = sources.select { |source| source.kind == "pray_ssh" }
      return {} if ssh_sources.empty?

      policy = load_policy_or_default
      ssh_sources.each_with_object({}) do |source, host_keys|
        rule = best_rule(policy, source.url)
        fingerprint = rule.allowed_host_keys.first
        host_keys[source.name] = fingerprint if fingerprint
      end
    end

    def verified_publisher(selected)
      Ed25519.verified_publisher(selected)
    end

    def enforce_registry_rule!(source_url, selected)
      rule = best_rule(load_policy_or_default, source_url)
      raise Error.integrity("registry source is blocked by trust policy") unless rule.allow == true

      verified = verified_publisher(selected)
      if rule.require_signed_packages && !verified
        raise Error.integrity("trust policy requires an Ed25519 signature")
      end
      return if rule.allowed_publishers.empty?
      return if verified && rule.allowed_publishers.any? { |key| normalize_key(key) == verified }

      raise Error.integrity("publisher is not trusted by registry policy")
    end

    def verify_publisher_fingerprint!(source_url, selected)
      return unless selected.signature
      return unless selected.signer_fingerprint

      policy = load_policy_or_default
      rule = best_rule(policy, source_url)
      return if rule.allowed_publishers.empty?

      normalized = normalize_key(selected.signer_fingerprint)
      trusted = rule.allowed_publishers.any? do |publisher|
        fingerprint_matches?(publisher, normalized)
      end
      return if trusted

      raise Error.integrity(
        "publisher fingerprint #{selected.signer_fingerprint} is not trusted for #{source_url}"
      )
    end

    def format_policy(policy)
      lines = ["[default]"]
      lines.concat(format_rule_lines(policy.default_rule))
      policy.rules.each do |rule|
        lines << ""
        lines << "[[rules]]"
        lines << "match_prefix = #{rule.match_prefix.inspect}" if rule.match_prefix
        lines.concat(format_rule_lines(rule))
      end
      lines.join("\n")
    end

    def format_rule_lines(rule)
      [
        "allow = #{rule.allow}",
        "require_signed_commit = #{rule.require_signed_commit}",
        "require_signed_packages = #{rule.require_signed_packages}",
        "allowed_signing_keys = #{toml_array(rule.allowed_signing_keys)}",
        "allowed_host_keys = #{toml_array(rule.allowed_host_keys)}",
        "allowed_publishers = #{toml_array(rule.allowed_publishers)}"
      ]
    end

    def toml_array(values)
      "[#{values.map(&:inspect).join(", ")}]"
    end

    def format_rule_block(scope, rule)
      lines = [
        scope,
        "  allow: #{rule.allow}",
        "  require_signed_commit: #{rule.require_signed_commit}",
        "  require_signed_packages: #{rule.require_signed_packages}",
        format_keyed_list("allowed_signing_keys", rule.allowed_signing_keys),
        format_keyed_list("allowed_host_keys", rule.allowed_host_keys),
        format_keyed_list("allowed_publishers", rule.allowed_publishers)
      ]
      "#{lines.join("\n")}\n"
    end

    def format_keyed_list(name, values)
      return "  #{name}: []" if values.empty?

      ["  #{name}:", *values.map { |value| "    - #{value}" }].join("\n")
    end

    def append_missing!(target, keys)
      added = 0
      keys.each do |key|
        normalized = normalize_key(key)
        next if normalized.empty?
        next if target.any? { |existing| normalize_key(existing) == normalized }

        target << normalized
        added += 1
      end
      added
    end
  end
end

require_relative "trust_ops"
