# frozen_string_literal: true

require "spec_helper"

RSpec.describe Pray::Hashing do
  it "keeps marker and normalized checksum bytes interoperable" do
    ["", "a", " \n\n", "a\r\nb\r", "ää\n\nβ\n", "a\n" * 100, "a\n\nend"].each do |body|
      canonical = body.gsub(/\r\n?/, "\n").sub(/\n+\z/, "")
      expect(described_class.marker_id(body)).to eq(Digest::SHA256.hexdigest(body)[0, 8])
      expect(described_class.checksum_managed_span_content(body)).to eq("sha256:#{Digest::SHA256.hexdigest(canonical)}")
    end
  end

  it "matches the locked span digest when verification reads the body line by line" do
    ["", "\r\n", "ää\r\n\r\nβ\r\n\r\n", "a\rb\nlast", " \n\n"].each do |body|
      lines = body.lines(chomp: true)
      expect(described_class.checksum_managed_body_line_refs(lines))
        .to eq(described_class.checksum_managed_span_content(body))
    end
  end
end
