# frozen_string_literal: true

require "spec_helper"

RSpec.describe Pray::UpdateDiff do
  def display(files, before = {})
    changes = Pray::GitFork::Changes.new(nil, nil, before, files, [], {}, files)
    package = Pray::ResolvedPackage.new(git_fork_changes: changes)
    described_class.display(Pray::ResolvedProject.new(packages: [package]))
  end

  it "shows a small change between large unchanged sections" do
    padding = "a\n" * 70_000
    output = display({"a" => "#{padding}new\n#{padding}"}, {"a" => "#{padding}old\n#{padding}"})
    expect(output).to include("@@ -70001,1 +70001,1 @@\n-old\n+new\n")
  end

  it "counts whole omitted files inside the byte budget" do
    size = 65_536 - display("a" => "x\n").bytesize
    output = display("a" => ("x" * size) + "\n", "b" => "extra")
    expect(output.bytesize).to be <= 65_536
    expect(output).to include("file diffs omitted")
  end

  it "escapes controls, marks missing LF and describes binary files" do
    output = display("a" => "x\r\nlast", "b" => "\0")
    expect(output).to include("--- /dev/null", '+x\u000d', "\\ No newline at end of file", "Binary file b: replaced")
  end
end
