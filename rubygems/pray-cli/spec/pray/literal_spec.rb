# frozen_string_literal: true

require "spec_helper"

RSpec.describe Pray::Literal do
  it "preserves equals signs, escaped quotes, and nested punctuation in a specification" do
    package = Pray.parse_package_spec(<<~'SPEC')
      Package::Specification.new do |spec|
        spec.name = "sample/base"
        spec.version = "1.0.0"
        spec.summary = "Ää = \"[x]\" # y" # trailing comment
        spec.metadata = {
          "key" => ["🙂", {flag: true}]
        }
      end
    SPEC
    expect(package.summary).to eq('Ää = "[x]" # y')
    expect(package.metadata.fetch("key").as_array.last.as_map.fetch("flag").as_bool).to be(true)
  end

  it "checks complete quotes and falls back for escapes and nested delimiters" do
    ["plain", 'name = "ää"', %q("a\"b"), %q('a"b'), '["("]'].each do |text|
      expect(described_class.is_balanced?(text)).to be(true)
      expect(described_class.is_balanced?(text + '"')).to be(false)
    end
    expect(described_class.is_balanced?('items = ["a"')).to be(false)
  end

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
