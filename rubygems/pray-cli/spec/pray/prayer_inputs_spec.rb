# frozen_string_literal: true

require "spec_helper"

RSpec.describe "prayer inputs" do
  let(:root) { File.expand_path("../../../..", __dir__) }
  let(:manifest) { File.read("#{root}/fixtures/render/inputs/Prayfile") }
  let(:spec) { File.read("#{root}/fixtures/render/inputs/packages/base/base.prayspec") }

  it "accepts typed project and export values" do
    parsed = Pray.parse_manifest(manifest)
    expect(parsed.symbols.fetch("enabled")).to be(false)
    expect(parsed.export_binds.dig("sample/base", "note", "name")).to eq("winner")
    package = Pray.parse_package_spec(spec)
    expected = JSON.parse(File.read("#{root}/testdata/shared/inputs/contract.json"))
    expect({"types" => package.types, "inputs" => package.inputs,
            "exports" => package.exports.transform_values(&:inputs)}).to eq(expected)
  end

  it "checks exclusive files in a full render" do
    project = Pray::Resolve.resolve_project("#{root}/fixtures/render/inputs/Prayfile")
    project.manifest.symbols.delete("count")
    expect { Pray::Render.render_project(project) }.to raise_error(Pray::Error)
  end

  it "rejects invalid publisher schemas and binds" do
    JSON.parse(File.read("#{root}/testdata/shared/inputs/invalid.json")).each do |from, to|
      expect { Pray.parse_package_spec(spec.sub(from, to)) }.to raise_error(Pray::Error)
    end
    %w[nil {} [[]]].each do |bad|
      expect { Pray.parse_manifest(manifest.sub("false", bad)) }.to raise_error(Pray::Error)
    end
    expect { Pray.parse_manifest(manifest.sub(":declared", ":other")) }.to raise_error(Pray::Error)
  end
end
