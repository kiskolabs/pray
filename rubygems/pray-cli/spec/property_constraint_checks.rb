# frozen_string_literal: true

require_relative "property_support"

generators = Polyrun::Property
component = generators.integer(min: 0, max: 12)
triple = generators.tuple(component, component, component)

generators.check(:pessimistic_ranges, input: generators.tuple(triple, triple),
  examples: [[[1, 4, 0], [1, 4, 3]], [[1, 4, 0], [2, 0, 0]], [[2, 2, 0], [2, 4, 1]]]) do |pair, check|
  (major, minor, patch), (next_major, next_minor, next_patch) = pair
  version = "#{next_major}.#{next_minor}.#{next_patch}"
  wide = "~> #{major}.#{minor}"
  narrow = "~> #{major}.#{minor}.#{patch}"
  wide_ok = next_major == major && next_minor >= minor
  narrow_ok = next_major == major && next_minor == minor && next_patch >= patch
  wide_actual = pray_value(check, :wide) { Pray::Constraint.version_satisfies(version, wide) }
  narrow_actual = pray_value(check, :narrow) { Pray::Constraint.version_satisfies(version, narrow) }
  combined_actual = pray_value(check, :combined) { Pray::Constraint.version_satisfies(version, "#{wide},#{narrow}") }
  check.assert(:wide, wide_actual == wide_ok) if pray_ok?(wide_actual)
  check.assert(:narrow, narrow_actual == narrow_ok) if pray_ok?(narrow_actual)
  check.assert(:combined, combined_actual == narrow_ok) if pray_ok?(combined_actual)
end

generators.check(:open_constraints, input: triple, examples: [[1, 0, 0], [0, 0, 0]]) do |parts, check|
  version = parts.join(".")
  empty = pray_value(check, :empty) { Pray::Constraint.version_satisfies(version, "") }
  star = pray_value(check, :star) { Pray::Constraint.version_satisfies(version, "*") }
  exact = pray_value(check, :exact) { Pray::Constraint.version_satisfies(version, version) }
  other = (parts[0] == 12) ? "0.0.0" : "12.0.0"
  mismatch = pray_value(check, :mismatch) { Pray::Constraint.version_satisfies(version, other) }
  check.assert(:empty, empty == true) if pray_ok?(empty)
  check.assert(:star, star == true) if pray_ok?(star)
  check.assert(:exact, exact == true) if pray_ok?(exact)
  check.assert(:mismatch, mismatch == false) if pray_ok?(mismatch)
end

generators.check(:caret_ranges, input: generators.tuple(triple, triple),
  examples: [[[1, 2, 0], [1, 9, 0]], [[1, 2, 0], [2, 0, 0]], [[0, 2, 0], [0, 2, 4]], [[0, 2, 0], [0, 3, 0]], [[0, 0, 0], [0, 0, 0]], [[0, 0, 0], [0, 0, 1]], [[0, 0, 0], [1, 0, 0]]]) do |pair, check|
  (major, minor, patch), (got_major, got_minor, got_patch) = pair
  version = "#{got_major}.#{got_minor}.#{got_patch}"
  lower = [got_major, got_minor, got_patch]
  floor = [major, minor, patch]
  bound = [major, minor, patch]
  pivot = bound.index(&:positive?) || bound.length - 1
  bound[pivot] += 1
  ((pivot + 1)...bound.length).each { |index| bound[index] = 0 }
  expected = (lower <=> floor) >= 0 && (lower <=> bound) < 0
  actual = pray_value(check, :caret) { Pray::Constraint.version_satisfies(version, "^#{major}.#{minor}.#{patch}") }
  check.assert(:caret, actual == expected) if pray_ok?(actual)
end

generators.check(:partial_comparisons, input: generators.tuple(triple, triple),
  examples: [[[1, 2, 0], [1, 2, 3]], [[1, 2, 0], [1, 3, 0]], [[1, 2, 0], [0, 9, 0]]]) do |pair, check|
  bound, candidate = pair
  [1, 2].each do |width|
    prefix = bound.take(width).join(".")
    later = (candidate.take(width) <=> bound.take(width)).positive?
    {">" => later, "<=" => !later}.each do |operator, expected|
      actual = pray_value(check, :compare) { Pray::Constraint.version_satisfies(candidate.join("."), "#{operator} #{prefix}") }
      check.assert(:compare, actual == expected) if pray_ok?(actual)
    end
  end
end

generators.check(:beta_line, input: generators.tuple(triple, triple),
  examples: [[[2, 0, 0], [2, 0, 0]], [[2, 1, 0], [2, 0, 0]], [[2, 0, 0], [3, 0, 0]]]) do |pair, check|
  (major, minor, _), candidate = pair
  line = "~> #{major}.#{minor}-beta"
  relative = (candidate <=> [major, minor, 0])
  ["-alpha", "-beta", "-beta.1", ""].each do |suffix|
    expected = candidate.first == major && (relative.positive? || (relative.zero? && suffix != "-alpha"))
    actual = pray_value(check, :beta) { Pray::Constraint.version_satisfies(candidate.join(".") + suffix, line) }
    check.assert(:beta, actual == expected) if pray_ok?(actual)
  end
end
