# frozen_string_literal: true

require_relative "terminal"
require_relative "trust"
require_relative "url_redaction"

module Pray
  module TrustPrompt
    module_function

    def import_signing_keys(source, repository, revision)
      policy = Trust.load_policy_or_default
      effective = Trust.best_rule(policy, source)
      display_source = UrlRedaction.redact_userinfo(source).inspect
      raise Error.integrity("source is blocked by trust policy: #{display_source}") unless effective.allow

      global = Terminal.env_truthy?("PRAY_TRUST_GLOBAL")
      rule = global ? policy.default_rule : effective
      keys = Trust.repository_signing_keys(repository, revision: revision)
      existing = rule.allowed_signing_keys.map { |key| Trust.normalize_key(key) }
      missing = keys.reject { |key| existing.include?(Trust.normalize_key(key)) }
      return if missing.empty?

      return unless confirm_import(missing, display_source, global)

      policy = Trust.load_policy_or_default
      effective = Trust.best_rule(policy, source)
      raise Error.integrity("source is blocked by trust policy: #{display_source}") unless effective.allow

      rule = global ? policy.default_rule : Trust.mutable_rule_for_match_prefix!(policy, source)
      added = Trust.append_missing!(rule.allowed_signing_keys, missing)
      Trust.save_policy(policy) if added.positive?
    end

    def confirm_import(missing, display_source, global)
      if Terminal.no_input_requested?
        raise Error.usage("--trust requires interactive consent; remove --no-input and run in a terminal for #{display_source}")
      end
      unless $stdin.tty? && $stderr.tty?
        raise Error.unsupported("--trust requires an interactive terminal to confirm signer key import for #{display_source}")
      end

      scope = global ? "default policy" : "source policy"
      $stderr.print("[pray][trust] Add #{missing.join(", ")} for #{display_source} to the #{scope}? [y/N]: ")
      $stderr.flush
      %w[y yes].include?($stdin.gets.to_s.strip.downcase)
    end
    private_class_method :confirm_import
  end
end
