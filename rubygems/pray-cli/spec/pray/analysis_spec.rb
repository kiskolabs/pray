# frozen_string_literal: true

require "spec_helper"

RSpec.describe Pray::Analysis do
  it "respects document boundaries and alphabetic marks" do
    root = File.expand_path("../../../../testdata/shared/analysis", __dir__)
    options, cases = described_class.settings(File.read(File.join(root, "options.json")))
    result = described_class.publisher(root, "sample.prayspec", options, cases, Pray::Analysis::Budget.new)
    docs = result.dig("reports", 0, "documents")
    expect(docs.size).to eq(3)
    expect(docs[0].dig("diversity", "mattr")).to eq(0)
    expect(docs[1].dig("diversity", "mattr")).to eq(0.777778)
    expect(docs[2].dig("words", "top")).to eq([["25", 2], ["اَب", 2]])
    expect(docs[2].fetch("tokens")).to eq(4)
  end

  it "preserves punctuation and ignored numbers in original sentences" do
    root = File.expand_path("../../../../testdata/shared/analysis", __dir__)
    options, cases = described_class.settings(File.read(File.join(root, "frequency.json")))
    result = described_class.publisher(root, "sample.prayspec", options, cases, Pray::Analysis::Budget.new)
    rows = result.fetch("reports").first.enum_for(:each)
    row = rows.find { |r| r["unit"] == "sentences" && r["normalized"] == "اَب" }
    expect(row.fetch("originals")).to eq([["اَب 25。", 1], ["اَب 25？", 1]])
    expect(row.fetch("locations")).to eq([[0, 1, 1, 0], [0, 1, 8, 1]])
  end
end
