# frozen_string_literal: true

require "spec_helper"
require "pray/update_preview"

RSpec.describe Pray::UpdatePreview do
  %w[actions empty].each do |name|
    it "matches the #{name} plan vector" do
      root = File.expand_path("../../../../fixtures/update-preview/#{name}", __dir__)
      input = JSON.parse(File.read("#{root}/input.json"))
      expect(described_class.canonical_json(input)).to eq(File.read("#{root}/canonical.json"))
      expect(described_class.id(input)).to eq(File.read("#{root}/plan").strip)
    end
  end
end
