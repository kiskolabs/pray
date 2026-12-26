# frozen_string_literal: true

# Shared by symbolic obligations and concrete trace checking. Absence is -1.
# An accepted legacy migration enters install as a complete, stale candidate.
TRANSITIONS = <<~SMT
  (define-fun undo-safe ((before Int) (written Int) (current Int)) Bool
    (or (= current before) (= current written) (= current (- 1))))
  (define-fun undo ((before Int) (written Int) (current Int)) Int
    (ite (undo-safe before written current) before current))
  (define-fun install-exit ((parse-error Int) (frozen Bool) (present Bool)
      (equivalent Bool) (destination-error Int) (stale-error Int)) Int
    (ite (distinct parse-error 0) parse-error
      (ite (and frozen (not present)) 6
        (ite (distinct destination-error 0) destination-error
          (ite (and frozen (not equivalent)) stale-error 0)))))
  (define-fun persist ((status Int) (keep Bool) (old Int) (desired Int)) Int
    (ite (or (distinct status 0) keep) old desired))
SMT

class TraceCheck
  def initialize
    @values = {nil => "(- 1)"}
    @checks = []
  end

  # Intern bytes by exact equality including comments, ordering and newlines.
  def id(bytes)
    @values[bytes] ||= @values.size
  end

  def expect(label, formula)
    @checks << [label, formula]
  end

  def verify!
    raise "empty trace" if @checks.empty?
    query = TRANSITIONS.dup
    @checks.each do |_, formula|
      query << "(push) (assert (not #{formula})) (check-sat) (pop)\n"
    end
    out, err, status = Open3.capture3("z3", "-in", "-smt2", stdin_data: query)
    results = out.split
    unless status.success? && err.empty? && results.size == @checks.size
      raise "invalid SMT result #{err} #{out.lines.grep(/error/).first}"
    end
    failures = @checks.zip(results).reject { |_, result| result == "unsat" }
    raise "trace mismatches #{failures.first(8).inspect}" unless failures.empty?
    puts "#{@checks.size} concrete transition obligations checked"
  end
end
