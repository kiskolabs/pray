# frozen_string_literal: true

module Pray
  module Constraint
    module_function

    def normalize_version_constraint(constraint)
      trimmed = constraint.strip
      return trimmed if trimmed.empty? || trimmed == "*"
      return trimmed if operator_prefixed?(trimmed)

      if bare_semver?(trimmed)
        "=#{trimmed}"
      else
        trimmed
      end
    end

    def version_satisfies(version, constraint)
      parts = constraint.to_s.split(",").map(&:strip).reject(&:empty?)
      return true if parts.empty?

      parsed = Gem::Version.new(version)
      parts.all? { |part| version_satisfies_one(parsed, part) }
    rescue ArgumentError => error
      raise Error.resolution(error.message)
    end

    def version_satisfies_one(version, constraint)
      normalized = normalize_version_constraint(constraint)
      return true if normalized.empty? || normalized == "*"

      if normalized.start_with?("~>", "^")
        range = release_range(normalized)
        return !version.prerelease? && range.satisfied_by?(version)
      end

      Gem::Requirement.new(normalized).satisfied_by?(version)
    end

    def pessimistic_constraint_for_version(version)
      parsed = Gem::Version.new(version)
      if parsed.segments[1].to_i.zero? && parsed.segments[2].to_i.zero?
        "~> #{parsed.segments[0]}.0"
      else
        "~> #{parsed.segments[0]}.#{parsed.segments[1]}"
      end
    end

    def latest_constraint_for_package(current_constraint, latest_version)
      normalized = normalize_version_constraint(current_constraint)
      return "*" if normalized == "*"
      return pessimistic_constraint_for_version(latest_version) if normalized.start_with?("~")

      if normalized.start_with?("^")
        parsed = Gem::Version.new(latest_version)
        return "^#{parsed.segments[0]}.#{parsed.segments[1]}"
      end

      if normalized.start_with?("=") || bare_semver?(current_constraint.strip)
        return "=#{latest_version}"
      end

      pessimistic_constraint_for_version(latest_version)
    end

    def release_range(constraint)
      text = constraint.sub(/\A(?:~>|\^)\s*/, "")
      unless text.match?(/\A\d+(?:\.\d+){0,2}\z/)
        raise Error.resolution("invalid version constraint: #{constraint}")
      end
      return Gem::Requirement.new(constraint) if constraint.start_with?("~>")

      numbers = text.split(".").map(&:to_i)
      pivot = numbers.index(&:positive?) || numbers.length - 1
      upper = numbers.take(pivot) << (numbers[pivot] + 1)
      Gem::Requirement.new(">= #{text}", "< #{upper.join(".")}")
    end

    def operator_prefixed?(text)
      text.start_with?("~>", "~", "^", "=", ">", "<") || text.include?("*")
    end

    def bare_semver?(text)
      Gem::Version.correct?(text)
    rescue
      false
    end
  end
end
