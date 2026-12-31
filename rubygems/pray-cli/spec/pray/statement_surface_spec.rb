# frozen_string_literal: true

require "spec_helper"

RSpec.describe Pray::StatementSurface do
  it "expands semicolon one-liner" do
    expect(
      described_class.expand_statement_surface(
        'pray do; support_email("a@pray-fixture.7c3e9a1b"); security_email("b@pray-fixture.7c3e9a1b"); end'
      )
    ).to eq([
      "pray do",
      'support_email "a@pray-fixture.7c3e9a1b"',
      'security_email "b@pray-fixture.7c3e9a1b"',
      "end"
    ])
  end

  it "expands brace block" do
    expect(
      described_class.expand_statement_surface(
        'pray{support_email("a@pray-fixture.7c3e9a1b");security_email("b@pray-fixture.7c3e9a1b")}'
      )
    ).to eq([
      "pray do",
      'support_email "a@pray-fixture.7c3e9a1b"',
      'security_email "b@pray-fixture.7c3e9a1b"',
      "end"
    ])
  end

  it "ignores quoted delimiters inside calls and brace blocks" do
    expect(described_class.expand_statement_surface('compose("a)b.md") do')).to eq(['compose "a)b.md" do'])
    expect(described_class.expand_statement_surface('pray{note("a}b")}')).to eq(["pray do", 'note "a}b"', "end"])
  end

  it "unwraps compose call parentheses" do
    expect(described_class.expand_statement_surface('compose("AGENTS.md") do')).to eq([
      'compose "AGENTS.md" do'
    ])
  end

  it "splits symbol call form" do
    expect(described_class.split_symbol_assignment('support_email("contact@pray-fixture.7c3e9a1b")')).to eq([
      "support_email",
      '"contact@pray-fixture.7c3e9a1b"'
    ])
  end

  it "leaves assignment map literals alone" do
    statement = 'spec.exports = { "AGENTS.md" => "templates/agents.md" }'
    expect(described_class.expand_statement_surface(statement)).to eq([statement])
  end
end
