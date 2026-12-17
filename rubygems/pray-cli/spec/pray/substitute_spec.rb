# frozen_string_literal: true

require "spec_helper"

RSpec.describe Pray::Substitute do
  it "replaces known symbols" do
    text = described_class.substitute_pray_symbols(
      "write ((pray:support_email)) or ((pray:security_email))",
      {
        "support_email" => "a@pray-fixture.7c3e9a1b",
        "security_email" => "b@pray-fixture.7c3e9a1b"
      }
    )
    expect(text).to eq("write a@pray-fixture.7c3e9a1b or b@pray-fixture.7c3e9a1b")
  end

  it "rejects unknown symbols" do
    expect do
      described_class.substitute_pray_symbols("((pray:missing))", {})
    end.to raise_error(Pray::Error, /unknown pray symbol/)
  end

  it "ignores spaced placeholder forms" do
    text = "(( pray:email )) ((pray : email))"
    expect(described_class.substitute_pray_symbols(text, {"email" => "a@pray-fixture.7c3e9a1b"})).to eq(text)
  end
end
