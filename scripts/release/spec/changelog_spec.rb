# frozen_string_literal: true

require "spec_helper"
require "tempfile"

RSpec.describe "release changelog helpers" do
  def with_fixture
    Tempfile.create("changelog") do |file|
      file.write(<<~CHANGELOG)
        # CHANGELOG

        ## 1.10.0 (2026-09-02)

        - Newer bullet.

        ## 1.2.0 (2026-07-14)

        - Middle bullet with `code`.
        - Second middle bullet.

        ## 1.1.0 (2026-07-14)

        - Older bullet.
      CHANGELOG
      file.flush
      yield file.path
    end
  end

  it "extracts one version section without neighboring versions or the title" do
    with_fixture do |path|
      section = bash_stdout(
        "changelog.sh",
        %(printf '%s\\n' "$(release_changelog_section #{Shellwords.escape(path)} 1.2.0)")
      )
      expect(section).to include("Middle bullet with `code`.")
      expect(section).to include("Second middle bullet.")
      expect(section).not_to include("Newer bullet")
      expect(section).not_to include("Older bullet")
      expect(section).not_to include("# CHANGELOG")
      expect(section.lines.first.chomp).to eq("## 1.2.0 (2026-07-14)")
    end
  end

  it "extracts the latest and oldest listed versions" do
    with_fixture do |path|
      latest = bash_stdout(
        "changelog.sh",
        %(printf '%s\\n' "$(release_changelog_section #{Shellwords.escape(path)} 1.10.0)")
      )
      oldest = bash_stdout(
        "changelog.sh",
        %(printf '%s\\n' "$(release_changelog_section #{Shellwords.escape(path)} 1.1.0)")
      )
      expect(latest).to include("Newer bullet.")
      expect(latest).not_to include("Middle bullet")
      expect(oldest).to include("Older bullet.")
      expect(oldest).not_to include("Middle bullet")
    end
  end

  it "rejects missing and partial version matches" do
    with_fixture do |path|
      expect(bash_status(
        "changelog.sh",
        %(release_changelog_section #{Shellwords.escape(path)} 9.9.9)
      )).not_to be_success
      expect(bash_status(
        "changelog.sh",
        %(release_changelog_section #{Shellwords.escape(path)} 1.1)
      )).not_to be_success
    end
  end

  it "builds a non-empty GitHub release title" do
    expect(bash_stdout("changelog.sh", 'release_github_release_title "1.17.0"')).to eq("v1.17.0")
  end

  it "lists version headings in document order" do
    with_fixture do |path|
      listed = bash_stdout(
        "changelog.sh",
        %(release_changelog_versions #{Shellwords.escape(path)})
      ).lines.map(&:chomp)
      expect(listed.first).to eq("1.10.0")
      expect(listed.size).to eq(3)
    end
  end
end
