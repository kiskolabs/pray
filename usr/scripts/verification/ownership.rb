# frozen_string_literal: true

# RFC 0030 §45. One well-formed pair in a previously owned target.
# Only equality is observed. No assumptions on the number of possible bodies.
marker = <<~SMT
  (declare-const previous Bool) (declare-const fresh Bool)
  (declare-const body Int) (declare-const old Int) (declare-const new Int)
  (define-fun changed () Bool (and previous (distinct old body)))
  (define-fun reject () Bool (and fresh changed (distinct new body)))
  (define-fun deleted () Bool (and (not fresh) previous (not changed)))
  (define-fun after () Int (ite (and fresh (not reject)) new body))
SMT
obligations("span", marker) do |check|
  check.call("active-divergence", "(and previous fresh (distinct body old) (distinct body new))",
    "(and reject (not deleted) (= after body))")
  check.call("adopt", "(and fresh changed (= body new))", "(and (not reject) (not deleted) (= after body))")
  check.call("replace", "(and previous fresh (= body old))", "(and (not reject) (not deleted) (= after new))")
  check.call("retire", "(and previous (not fresh) (= body old))", "deleted")
  check.call("preserve", "(and (not fresh) (or changed (not previous)))", "(and (not deleted) (= after body))")
end

# Maps keyed only by package name retain the last value. Compare with
# checking both original rows. Use distinct abstract versions for the witness.
rows = <<~SMT
  (declare-const first Int) (declare-const second Int) (declare-const expected Int)
  (declare-const key Int) (declare-const table (Array Int Int))
  (define-fun lookup ((a Int) (b Int)) Int (select (store (store table key a) key b) key))
  (define-fun accepted ((a Int) (b Int)) Bool (= (lookup a b) expected))
  (declare-const other-key Int)
  (declare-const required (Array Int Int))
  (define-fun checked ((k Int) (a Int) (l Int) (b Int)) Bool
    (let ((rows (store (store table k a) l b)))
      (and (distinct k l) (= (select rows k) (select required k))
           (= (select rows l) (select required l)))))
  (define-fun both () Bool (and (= first expected) (= second expected)))
SMT
obligations("package-rows", rows) do |check|
  check.call("unique-rows", "true",
    "(= (checked key first other-key second) (and (distinct key other-key) (= first (select required key)) (= second (select required other-key))))")
  check.call("unique-order", "true",
    "(= (checked key first other-key second) (checked other-key second key first))")
  check.call("identical", "(= first second)", "(= (accepted first second) both)")
  check.call("order-independent", "(and (distinct first second) (= second expected))",
    "(= (accepted first second) (accepted second first))", witness: true)
  check.call("all-rows-checked", "(accepted first second)", "both", witness: true)
end
