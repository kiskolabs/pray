# frozen_string_literal: true

require_relative "transitions"

# RFC 0071. A snapshot value includes absence. An entry records the exact
# preimage of one path. The rest of the prefix is an arbitrary array.
journal = TRANSITIONS + <<~SMT
  (declare-const prefix (Array Int Int))
  (declare-const key Int) (declare-const other Int)
  (declare-const written Int) (declare-const current Int)
  (declare-const n Int) (declare-const undone Int)
  (define-fun absent () Int (- 1))
  (define-fun original () Int (select prefix key))
  (define-fun applied () (Array Int Int) (store prefix key written))
  (define-fun disk () (Array Int Int) (store applied key current))
  (define-fun safe () Bool (undo-safe original written current))
  (define-fun recovered () (Array Int Int) (store disk key (undo original written current)))
  (define-fun remaining () Int (- n undone))
  (define-fun index () Int (- remaining 1))
  (assert (and (>= n 0) (<= 0 undone) (<= undone n)))
SMT
obligations("journal", journal) do |check|
  check.call("empty", "(= n 0)", "(and (= remaining 0) (< index 0))")
  check.call("reverse-index", "(> remaining 0)", "(and (<= 0 index) (< index n) (= index (- n (+ undone 1))))")
  check.call("decreasing-rank", "(> remaining 0)", "(and (>= index 0) (< index remaining))")
  check.call("undo-last-write", "(= current written)", "(= recovered prefix)")
  check.call("resume-before-undo-record", "(= current original)", "(= recovered prefix)")
  check.call("absent", "(= current absent)", "(= recovered prefix)")
  check.call("preserve-other-keys", "(distinct key other)", "(= (select recovered other) (select prefix other))")
  check.call("refuse-conflict", "(and (distinct current absent) (distinct current original) (distinct current written))", "(and (not safe) (= recovered disk))")
  check.call("unconditional-restore-loses-edit", "(and (distinct current absent) (distinct current original) (distinct current written))",
    "(= (store disk key original) disk)", witness: true)
end

# RFC 0020. Equality of records excludes the producer, equality of bytes does not.
# The proposed output bytes can differ from the installed bytes even if records agree.
install = TRANSITIONS + <<~SMT
  (declare-const present Bool) (declare-const complete Bool) (declare-const producer-label Bool)
  (declare-const frozen Bool) (declare-const locked Bool)
  (declare-const current Bool) (declare-const verified Bool)
  (declare-const record Int) (declare-const desired Int)
  (declare-const old-bytes Int) (declare-const new-bytes Int)
  (define-fun equivalent () Bool (and present complete producer-label (= record desired)))
  (define-fun stop () Bool
    (or (and present (not (and complete producer-label)))
        (and (or frozen locked) (not equivalent))
        (and frozen (not (and current verified)))))
  (define-fun status () Int
    (install-exit (ite (and present (not (and complete producer-label))) 2 0)
      (or frozen locked) present equivalent (ite (and frozen (not (and current verified))) 6 0) 6))
  (define-fun after () Int (persist status equivalent old-bytes new-bytes))
SMT
obligations("lock", install) do |check|
  check.call("exit-refines-stop", "true", "(= stop (distinct status 0))")
  check.call("write", "(and (not stop) (not equivalent))", "(= after new-bytes)")
  check.call("frozen", "(and frozen (not stop))", "(and equivalent current verified)")
  check.call("locked", "(and locked (not stop))", "equivalent")
  check.call("unchanged", "(or equivalent frozen locked)", "(= old-bytes after)")
  check.call("incomplete", "(and present (not complete))", "(and stop (= after old-bytes))")
  check.call("rewriting-equivalent-lock", "(and equivalent (distinct old-bytes new-bytes))",
    "(= after new-bytes)", witness: true)
end

# RFC 0104. Rust filters on the largest publication second in each row.
cursor = <<~SMT
  (declare-const since Int) (declare-const recorded Int) (declare-const next Int)
  (assert (and (>= since 0) (= recorded since) (>= next recorded) (<= next 253402300799)))
  (define-fun visible () Bool (not (<= next since)))
  (define-fun replay () Bool (or (= since 0) (> next (- since 1))))
SMT
obligations("federation", cursor) do |check|
  check.call("overlap", "true", "replay")
  check.call("later-second", "(> next recorded)", "visible")
  check.call("same-second", "(= next recorded)", "visible", witness: true)
end
