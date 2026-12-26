# frozen_string_literal: true

# RFC 0050 and 0061, after destination and content validation. The classifier
# supplies the result of cryptographic verification. Keys are absent, bad or usable.
policy = <<~SMT
  (declare-datatypes () ((Key absent bad usable) (Action refuse plan preserve sign legacy)))
  (declare-const flag Key) (declare-const env Key)
  (declare-const dry Bool) (declare-const local Bool) (declare-const resign Bool)
  (declare-const matching Bool) (declare-const verified Bool)
  (declare-const stored-ed25519 Bool)
  (define-fun key () Key (ite (= flag absent) env flag))
  (define-fun current () Bool (and local matching verified))
  (define-fun action () Action
    (ite (= key bad) refuse
    (ite (and resign (or (not local) dry (= key absent))) refuse
    (ite dry plan
    (ite (and current (not resign)) preserve
    (ite (= key usable) sign legacy))))))
SMT
obligations("signing", policy) do |check|
  check.call("explicit-precedence", "(not (= flag absent))", "(= key flag)")
  check.call("reject-bad-input", "(or (= flag bad) (and (= flag absent) (= env bad)))", "(= action refuse)")
  check.call("no-dry-write", "dry", "(or (= action refuse) (= action plan))")
  check.call("resign", "resign", "(= action (ite (and local (not dry) (= key usable)) sign refuse))")
  check.call("preservation", "true",
    "(= (= action preserve) (and current (not resign) (not dry) (not (= key bad))))")
  check.call("legacy-only-without-key", "(= action legacy)", "(and (= flag absent) (= env absent) (not resign))")
  # Supplying a key is insufficient to upgrade an unchanged legacy row.
  check.call("automatic-upgrade", "(and current (not stored-ed25519) (= flag usable) (not dry) (not resign))",
    "(= action sign)", witness: true)
end
