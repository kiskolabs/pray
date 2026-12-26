# frozen_string_literal: true

require_relative "clients"
require_relative "transitions"

# Construct inputs from the independent old fixture. Never seed the oracle
# with the lock, classification or output of a client under test.
LEGACY = File.binread("#{__dir__}/legacy/Prayfile.lock")
BODY = File.binread("#{__dir__}/legacy/INSTRUCTIONS.md")
COMPLETE = LEGACY.sub("\n\n", "\nsource = []\n\n")
VERSION = File.read("Cargo.toml").match(/^version = "(.*?)"/)[1]
INPUTS = %w[Prayfile packages/base/base.prayspec packages/base/exports/note.md].freeze

def cases
  row = COMPLETE.match(/^\[\[package\]\].*?\n\n/m)[0]
  other = row.sub("1.0.0", "1.0.1")
  # Alternate key and value spelling exercises TOML normalization, including
  # equivalent identities that must collide before building an index.
  quoted = COMPLETE.sub("source = []", %q{"source" = [ ] # empty}).sub("sample/base", 'sample\u002fbase')
  alternate = other.sub("sample/base", 'sample\u002fbase')
  [
    [:new, nil, nil, 0, false],
    [:normalized, quoted, BODY, 0, true],
    [:trivia, "# retained\n" + COMPLETE.gsub("\n", "\r\n"), BODY, 0, true],
    [:stale, COMPLETE.sub(/^manifest_hash = .*/, 'manifest_hash = "old"'), BODY, 0, false],
    [:missing, COMPLETE, nil, 0, true],
    [:edited, COMPLETE, BODY.sub("resolver fixture", "manual"), 0, true],
    [:legacy, LEGACY, BODY, 2, false],
    [:malformed, COMPLETE + "[[broken", BODY, 2, false],
    [:unknown, COMPLETE + "[[verification_record]]\n", BODY, 8, false],
    [:duplicate, COMPLETE.sub(row, alternate + row), BODY, 2, false],
    [:reverse, COMPLETE.sub(row, row + alternate), BODY, 2, false]
  ]
end

def read_bytes(path)
  File.binread(path) if File.exist?(path)
end

def check(trace, tool, root, state, frozen)
  label, old, body, parse_error, equivalent = state
  parse_error = 0 if label == :legacy && !frozen
  destination_error = case label
  when :missing then frozen ? {"rust" => 1, "ruby" => 5, "typescript" => 6}.fetch(tool) : 0
  when :edited then frozen && tool == "typescript" ? 6 : 5
  else 0
  end
  stale = tool == "typescript" ? 3 : 6
  producer = "pray #{VERSION}" + (tool == "typescript" ? " (typescript)" : "")
  desired = COMPLETE.sub("pray 1.27.0", producer)
  lock = "#{root}/Prayfile.lock"
  output = "#{root}/INSTRUCTIONS.md"
  File.binwrite(lock, old) if old
  File.binwrite(output, body) if body
  inputs = INPUTS.map { |path| File.binread("#{root}/#{path}") }
  code, _, error = invoke(tool, root, "install", "--offline", *(frozen ? ["--frozen"] : []))
  tag = "#{tool}/#{label}/#{frozen ? "frozen" : "install"}"
  raise "#{tag} changed input" unless inputs == INPUTS.map { |path| File.binread("#{root}/#{path}") }
  raise "#{tag} pending transaction" if File.exist?("#{root}/.pray/write-state/journal")
  actual = read_bytes(lock)
  result = read_bytes(output)
  trace.expect("#{tag} exit #{code} #{error.lines.first}", <<~SMT)
    (let ((rc (install-exit #{parse_error} #{frozen} #{!old.nil?} #{equivalent} #{destination_error} #{stale})))
      (and (= rc #{code})
        (= (persist rc #{equivalent} #{trace.id(old)} #{trace.id(desired)}) #{trace.id(actual)})
        (= (persist rc #{frozen} #{trace.id(body)} #{trace.id(BODY)}) #{trace.id(result)})))
  SMT
end

trace = TraceCheck.new
TOOLS.keys.product(cases, [true, false]).each do |tool, state, frozen|
  Dir.mktmpdir do |root|
    FileUtils.cp_r("fixtures/resolver/path-package/.", root)
    check(trace, tool, root, state, frozen)
  end
end
trace.verify!
