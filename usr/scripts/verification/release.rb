# frozen_string_literal: true

# RFC 0129. Compare the ordered guard failures in the three implementations
# to a set of independently applicable release rules. Input is a resolved
# version. 'listed' and 'omission' can both hold for distinct documents.
policy = <<~SMT
  (declare-const publish Bool) (declare-const strict Bool) (declare-const metadata Bool)
  (declare-const declared Bool) (declare-const blank Bool) (declare-const listed Bool)
  (declare-const author Bool) (declare-const holder Bool) (declare-const converted Bool)
  (declare-const source Bool) (declare-const omission Bool)
  (declare-const uri-ok Bool) (declare-const notice-ok Bool) (declare-const text-ok Bool)
  (assert (not (and metadata strict)))
  (assert (=> (not declared) blank))
  (define-fun required () Bool (or publish strict))
  (define-fun refuse () Bool
    (or (and (or required metadata declared) blank)
        (and declared (not listed) (not metadata))
        (and required (not author) (not holder))
        (and required converted (not source))
        (not uri-ok) (not notice-ok) (not text-ok)
        (and strict omission)))
  (define-fun ordinary () Bool (or (not declared) (and (not blank) listed)))
  (define-fun legal-id () Bool (and declared (not blank)))
  (define-fun attribution () Bool (and (or author holder) (=> converted source)))
  (define-fun permit () Bool
    (and uri-ok notice-ok text-ok
         (ite metadata legal-id ordinary)
         (=> strict (not omission))
         (=> (or publish strict) (and legal-id attribution))))
SMT
obligations("release", policy) do |check|
  check.call("policy", "true", "(= (not refuse) permit)")
  check.call("strict-files", "(and strict (not refuse))", "(and listed (not omission))")
  check.call("converted-source", "(and publish converted (not refuse))", "source")
  check.call("metadata-documents", "(and metadata (not text-ok))", "refuse")
  check.call("metadata-exception", "(and metadata publish (not refuse))", "listed", witness: true)
end
