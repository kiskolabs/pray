# frozen_string_literal: true

require "spec_helper"

RSpec.describe Pray::Literal do
  it "finds top-level tokens after Unicode and ignores nested tokens" do
    input = '"ää:ää", metadata: { nested: true }'

    expect(described_class.find_top_level(input, ":")).to eq(17)
    expect(input[17]).to eq(":")
  end

  it "distinguishes absent, nested and top-level delimiters in quoted arguments" do
    ["plain", "heittäjä", "🙂"].each do |text|
      expect(Pray::Literal.find_top_level(text, "=>")).to be_nil
      nested = %(["#{text} =>", {"key" => true}])
      expect(Pray::Literal.find_top_level(nested, "=>")).to be_nil
      expect(Pray::Literal.find_top_level("#{nested} => 2", "=>")).to eq(nested.length + 1)
    end
  end
end
