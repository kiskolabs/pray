# frozen_string_literal: true

# RFC 0010 §16. Inputs are parsed ordinary release triples.
order = <<~SMT
  (declare-const x Int) (declare-const y Int) (declare-const z Int)
  (declare-const a Int) (declare-const b Int) (declare-const c Int)
  (assert (and (>= x 0) (>= y 0) (>= z 0) (>= a 0) (>= b 0) (>= c 0)))
  (define-fun lt ((i Int) (j Int) (k Int)) Bool
    (or (< x i) (and (= x i) (or (< y j) (and (= y j) (< z k))))))
  (define-fun floor-ok () Bool (not (lt a b c)))
  (define-fun wide () Bool (and (= x a) (>= y b)))
  (define-fun narrow () Bool (and (= x a) (= y b) (>= z c)))
  (define-fun caret () Bool
    (ite (> a 0) (lt (+ a 1) 0 0)
      (ite (> b 0) (lt 0 (+ b 1) 0) (lt 0 0 (+ c 1)))))
SMT
obligations("ranges", order) do |check|
  check.call("wide", "true", "(= wide (and (not (lt a b 0)) (lt (+ a 1) 0 0)))")
  check.call("narrow", "true", "(= narrow (and floor-ok (lt a (+ b 1) 0)))")
  check.call("caret", "true", <<~SMT)
    (= (and floor-ok caret)
       (ite (> a 0) (and (= x a) floor-ok)
         (ite (> b 0) narrow (and (= x a) (= y b) (= z c)))))
  SMT
  check.call("partial", "true", "(= (or (> x a) (and (= x a) (> y b))) (not (lt a (+ b 1) 0)))")
  check.call("intersection", "narrow", "wide")
end

# RFC 0020 §35 and RFC 0050 §60. Induct on the processed prefix of a catalog.
# Unique precedence ranks are nonnegative. -1 denotes no eligible row.
fold = <<~SMT
  (declare-const best Int) (declare-const next Int) (declare-const prior Int)
  (declare-const locked Int) (declare-const allowed Bool) (declare-const yanked Bool)
  (assert (and (>= best -1) (>= next 0) (>= locked -1)))
  (define-fun eligible () Bool (and allowed (not yanked)))
  (define-fun step () Int (ite (and eligible (> next best)) next best))
  (define-fun result () Int (ite (>= locked 0) locked step))
SMT
obligations("selection", fold) do |check|
  check.call("empty-prefix", "(= best -1)", "(= step (ite eligible next -1))")
  check.call("prefix-upper-bound", "(and (>= prior 0) (<= prior best))", "(>= step prior)")
  check.call("new-upper-bound", "eligible", "(>= step next)")
  check.call("membership", "true", "(or (= step best) (and eligible (= step next)))")
  check.call("no-eligible-row", "true", "(= (= step -1) (and (= best -1) (not eligible)))")
  check.call("retain-compatible-pin", "(>= locked 0)", "(= result locked)")
  check.call("skip-yanked", "(and yanked (= locked -1) (distinct next best))", "(distinct result next)")
end

# Independently validate the finite search oracle in resolve_catalogs.rs.
# Each parent's two releases pin one of four C,D pairs. D=0 admits 0 and 1.
(2..4).each do |n|
  options = n.times.map { |i| ["a#{i}", "b#{i}"] }
  declarations = options.flatten.map { |id| "(declare-const #{id} Int) (assert (and (<= 0 #{id}) (< #{id} 4)))" }
  declarations << "(declare-const pinned Bool)"
  assignments = [0, 1].repeated_permutation(n).map do |bits|
    chosen = options.zip(bits).map { |pair, bit| pair.fetch(bit) }
    "(and (= #{chosen.join(" ")}) (or (not pinned) (< #{chosen.first} 2)))"
  end
  intersection = 4.times.map do |pair|
    members = options.map { |a, b| "(or (= #{a} #{pair}) (= #{b} #{pair}))" }
    "(and (or (not pinned) (< #{pair} 2)) #{members.join(" ")})"
  end
  obligations("parents-#{n}", declarations.join("\n")) do |check|
    check.call("feasibility", "true", "(= (or #{assignments.join(" ")}) (or #{intersection.join(" ")}))")
  end
end
