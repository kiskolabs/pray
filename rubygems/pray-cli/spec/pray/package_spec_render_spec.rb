# frozen_string_literal: true

require "spec_helper"

RSpec.describe Pray::PackageSpecRender do
  it "round-trips a fork spec with upstream" do
    spec = Pray.parse_package_spec(<<~PRAYSPEC).canonicalized
      Package::Specification.new do |spec|
        spec.name = "fork/base"
        spec.version = "1.0.0"
        spec.summary = "forked guidance"
        spec.files = ["README.md", "exports/a.md"]
        spec.exports = {
          "a" => {
            type: "fragment",
            path: "exports/a.md",
            summary: "A"
          }
        }
        spec.upstream "sample/base", "~> 1.4"
      end
    PRAYSPEC

    rendered = described_class.render_package_spec(spec)
    parsed = Pray.parse_package_spec(rendered).canonicalized
    expect(parsed.name).to eq("fork/base")
    expect(parsed.upstream.name).to eq("sample/base")
    expect(parsed.upstream.constraint).to eq("~> 1.4")
    expect(parsed.exports.fetch("a").path).to eq("exports/a.md")
  end

  it "round-trips every supported field" do
    spec = Pray.parse_package_spec(<<~PRAYSPEC).canonicalized
      Package::Specification.new do |spec|
        spec.name = "fork/base"
        spec.version = "1.0.0"
        spec.summary = "summary"
        spec.description = "description"
        spec.authors = ["Author"]
        spec.maintainers = ["Kim"]
        spec.license = "MIT"
        spec.homepage = "https://pray-fixture.7c3e9a1b"
        spec.source_code_uri = "https://pray-fixture.7c3e9a1b/source"
        spec.changelog_uri = "https://pray-fixture.7c3e9a1b/changelog"
        spec.upstream_uri = "https://upstream.5ce91e"
        spec.upstream_license = "MIT"
        spec.copyright = "Team"
        spec.modified = "Edited"
        spec.notice = "NOTICE"
        spec.prayfile_version = "1"
        spec.files = ["a.md", "NOTICE"]
        spec.exports = {
          "a" => {
            type: "fragment",
            path: "a.md",
            summary: "A",
            only: ["tool_a"],
            except: ["tool_b"],
            default_path: "A.md"
          }
        }
        spec.skills = {
          "review" => { path: "skills/review", summary: "Review" }
        }
        spec.templates = {
          "note" => { path: "templates/note.md", summary: "Note" }
        }
        spec.adapters = { "tool" => "adapter" }
        spec.targets = ["tool_a"]
        spec.related = ["sample/testing", " ../security ", "/shared/accessibility", "https://prayers.a403e82c/incident?view=full#response", "sample/testing"]
        spec.add_optional_dependency "sample/common", "~> 1.0"
        spec.metadata = { "labels" => ["stable", :tool-a], "policy" => { "enabled" => true, "fallback" => nil }, "priority" => 1 }
        spec.upstream "sample/base", "~> 1.4"
      end
    PRAYSPEC

    parsed = Pray.parse_package_spec(described_class.render_package_spec(spec)).canonicalized
    expect(parsed.related).to eq(
      ["../security", "/shared/accessibility", "https://prayers.a403e82c/incident?view=full#response", "sample/testing"]
    )
    expect(parsed).to eq(spec)
  end

  it "rejects ambiguous related prayer references" do
    ["testing", "sample/testing?latest", "sample\\testing", "https://user@prayers.a403e82c/testing"].each do |reference|
      expect do
        Pray.parse_package_spec(<<~PRAYSPEC)
          Package::Specification.new do |spec|
            spec.name = "sample/review"
            spec.related = [#{reference.inspect}]
            spec.files = ["README.md"]
          end
        PRAYSPEC
      end.to raise_error(Pray::Error, /related prayer/)
    end
  end

  it "does not repeat rejected related reference credentials" do
    expect do
      Pray.parse_package_spec(<<~PRAYSPEC)
        Package::Specification.new do |spec|
          spec.name = "sample/review"
          spec.related = ["https://private-user@prayers.a403e82c/testing"]
          spec.files = ["README.md"]
        end
      PRAYSPEC
    end.to raise_error(Pray::Error) { |error| expect(error.message).not_to include("private-user") }
  end

  it "rejects the legacy associated_prayers field" do
    expect do
      Pray.parse_package_spec(<<~PRAYSPEC)
        Package::Specification.new do |spec|
          spec.name = "sample/review"
          spec.associated_prayers = ["sample/testing"]
          spec.files = ["README.md"]
        end
      PRAYSPEC
    end.to raise_error(Pray::Error, /unsupported assignment/)
  end

  it "keeps local-only content files after a dirty refresh" do
    local = Pray.parse_package_spec(<<~PRAYSPEC)
      Package::Specification.new do |spec|
        spec.name = "fork/base"
        spec.version = "1.0.0"
        spec.files = ["a.md", "extra.md"]
        spec.upstream "sample/base", "~> 1.4"
      end
    PRAYSPEC
    upstream = Pray.parse_package_spec(<<~PRAYSPEC)
      Package::Specification.new do |spec|
        spec.name = "sample/base"
        spec.version = "1.4.4"
        spec.files = ["a.md"]
      end
    PRAYSPEC

    refreshed = described_class.fork_spec_after_refresh(
      local, upstream, false, ["a.md", "extra.md"]
    )
    expect(refreshed.files).to eq(["a.md", "extra.md"])
  end

  it "omits an empty version" do
    spec = Pray.parse_package_spec(<<~PRAYSPEC)
      Package::Specification.new do |spec|
        spec.name = "project"
        spec.files = ["exports/project.md"]
      end
    PRAYSPEC
    rendered = described_class.render_package_spec(spec)
    expect(rendered).not_to include("spec.version")
  end
end
