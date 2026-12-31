# frozen_string_literal: true

require "spec_helper"

RSpec.describe "release coordinated version helpers" do
  def call(expression)
    bash_stdout("common.sh", expression)
  end

  it "computes max and patch bump" do
    expect(call('release_version_max "1.18.0" "1.18.1"')).to eq("1.18.1")
    expect(call('release_bump_patch "1.18.1"')).to eq("1.18.2")
    expect(call('release_bump_patch "1.19.0"')).to eq("1.19.1")
  end

  it "skips a one-surface max when choosing the next coordinated version" do
    expect(call('release_next_coordinated_from "1.18.0" "1.18.0" "1.18.1"')).to eq("1.18.2")
    expect(call('release_next_coordinated_from "1.18.0" "1.19.0" "1.18.1"')).to eq("1.19.1")
    expect(call('release_next_coordinated_from "1.19.0" "1.18.0" "1.18.1"')).to eq("1.19.1")
    expect(call('release_next_coordinated_from "1.18.2" "1.18.2" "1.18.2"')).to eq("1.18.2")
    expect(call('release_next_coordinated_from "1.19.0" "1.19.0" "1.18.1"')).to eq("1.19.0")
  end

  it "classifies publish kind for one-surface cuts and drift" do
    expect(call('release_publish_kind "1.18.0" "1.18.0" "1.18.1"')).to eq("gem")
    expect(call('release_publish_kind "1.18.0" "1.19.0" "1.18.1"')).to eq("npm")
    expect(call('release_publish_kind "1.19.0" "1.18.0" "1.18.1"')).to eq("crates")
    expect(call('release_publish_kind "1.18.2" "1.18.2" "1.18.2"')).to eq("aligned")
    expect(call('release_publish_kind "1.19.0" "1.19.0" "1.18.1"')).to eq("drift")
  end

  it "keeps jsr.json aligned with npm and lists coordinated changelog versions" do
    root = Shellwords.escape(repo_root)
    expect(bash_status("common.sh", %(release_assert_jsr_match #{root}))).to be_success
    %w[
      1.18.0 1.19.0 1.20.0 1.21.0 1.22.0 1.23.0 1.24.0 1.25.0
      1.26.0 1.26.1 1.26.2 1.26.3 1.27.0 1.27.1 1.28.0 1.29.0 1.30.0 1.31.0 1.32.0 1.33.0 2.0.0
      2.1.0 2.1.1
    ].each do |version|
      expect(bash_status(
        "common.sh",
        %(release_assert_coordinated_changelog #{root} "#{version}")
      )).to be_success, "expected #{version} to be coordinated"
    end
    expect(bash_status(
      "common.sh",
      %(release_assert_coordinated_changelog #{root} "1.18.1")
    )).not_to be_success
  end

  it "reports the live next coordinated version as the workspace version when aligned" do
    workspace = call(%(release_read_workspace_version #{Shellwords.escape(repo_root)}))
    expect(call(%(release_next_coordinated_version #{Shellwords.escape(repo_root)}))).to eq(workspace)
  end
end
