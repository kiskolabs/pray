# frozen_string_literal: true

require "open3"

# A theorem needs satisfiable premises and an unsatisfiable counterexample.
# A witness instead requires a concrete model of the negation.
def obligations(name, declarations)
  count = 0
  check = lambda do |id, guard, conclusion, witness: false|
    query = <<~SMT
      (set-option :timeout 15000)
      #{declarations}
      (assert #{guard})
      (check-sat)
      (assert (not #{conclusion}))
      (check-sat)
    SMT
    query << "(get-model)\n" if witness
    out, err, status = Open3.capture3("z3", "-in", "-smt2", stdin_data: query)
    expected = witness ? %w[sat sat] : %w[sat unsat]
    answers = witness ? out.lines.first(2).map(&:strip) : out.split
    unless status.success? && answers == expected && err.empty? && (!witness || out.include?("define-fun"))
      warn query
      abort "#{name}/#{id}: expected #{expected.inspect}, got #{out} #{err}"
    end
    puts "#{name}/#{id} #{witness ? "counterexample" : "proved"}"
    puts out.lines.drop(2) if witness && ARGV.include?("--models")
    count += 1
  end
  yield check
  raise "empty proof group" if count.zero?
end

require_relative "selection"
require_relative "state"
require_relative "release"
require_relative "ownership"
require_relative "signing_policy"
