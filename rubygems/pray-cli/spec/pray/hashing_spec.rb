# frozen_string_literal: true

require "spec_helper"

RSpec.describe Pray::Hashing do
  it "matches the locked span digest when verification reads the body line by line" do
    ["", "\r\n", "ää\r\n\r\nβ\r\n\r\n", "a\rb\nlast", " \n\n"].each do |body|
      lines = body.lines(chomp: true)
      expect(described_class.checksum_managed_body_line_refs(lines))
        .to eq(described_class.checksum_managed_span_content(body))
    end
  end
end
