# frozen_string_literal: true

require "spec_helper"

RSpec.describe Pray::PackageLicense do
  it "recognizes only root documents" do
    %w[NOTICE LICENSE LICENSE-MIT].each { |name| expect(described_class.document?(name)).to be(true) }
    ["LICENSE- ", "LICENSE-X/y", "LICENSE-x\\y", "licenses/LICENSE", "notice"].each do |name|
      expect(described_class.document?(name)).to be(false)
    end
  end

  it "checks the entire text without changing the source buffer" do
    ["", " \t\u3000", "Terms\0", "A\xff"].each do |text|
      expect(described_class.invalid_document("LICENSE" => text.b)).to eq("LICENSE")
    end
    ["Terms\n", " © Author\n", "使用許諾"].each do |text|
      bytes = text.b.freeze
      expect(described_class.invalid_document("NOTICE" => bytes)).to be_nil
      expect(bytes.encoding).to eq(Encoding::BINARY)
    end
  end
end
