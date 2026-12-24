# frozen_string_literal: true

require "spec_helper"

RSpec.describe "release crates.io status helpers" do
  it "keeps the repository license in every published crate" do
    license = File.binread(File.join(repo_root, "LICENSE.md"))
    %w[pray-core pray-transport pray-cli].each do |name|
      expect(File.binread(File.join(repo_root, "crates", name, "LICENSE.md"))).to eq(license)
    end
  end

  def call(expression)
    bash_stdout("crates_status.sh", expression)
  end

  it "detects already-exists cargo messages and ignores unrelated errors" do
    exists_error = "error: crate pray-core@1.19.0 already exists on crates.io index"
    exists_warning = "warning: crate pray-core@1.19.0 already exists on crates.io index"
    other = "error: failed to prepare local package for uploading"
    expect(bash_status("crates_status.sh", %(release_cargo_already_exists #{Shellwords.escape(exists_error)}))).to be_success
    expect(bash_status("crates_status.sh", %(release_cargo_already_exists #{Shellwords.escape(exists_warning)}))).to be_success
    expect(bash_status("crates_status.sh", %(release_cargo_already_exists #{Shellwords.escape(other)}))).not_to be_success
  end

  it "treats crates.io cargo info as published and workspace info as local" do
    local_info = <<~INFO
      pray-core
      version: 1.19.0 (from ./crates/pray-core)
      license: MIT
    INFO
    registry_info = <<~INFO
      pray-core
      version: 1.19.0
      crates.io: https://crates.io/crates/pray-core/1.19.0
      license: MIT
    INFO
    expect(bash_status(
      "crates_status.sh",
      %(release_crates_io_info_is_published "pray-core" "1.19.0" #{Shellwords.escape(local_info)})
    )).not_to be_success
    expect(bash_status(
      "crates_status.sh",
      %(release_crates_io_info_is_published "pray-core" "1.19.0" #{Shellwords.escape(registry_info)})
    )).to be_success
    expect(bash_status(
      "crates_status.sh",
      %(release_crates_io_info_is_published "pray-core" "1.18.0" #{Shellwords.escape(registry_info)})
    )).not_to be_success
  end

  it "maps publish outcomes to skip, ok, or fail" do
    exists_error = "error: crate pray-core@1.19.0 already exists on crates.io index"
    other = "error: failed to prepare local package for uploading"
    expect(call('release_crate_publish_outcome yes 0 ""')).to eq("skip")
    expect(call('release_crate_publish_outcome no 0 "Uploading"')).to eq("ok")
    expect(call(%(release_crate_publish_outcome no 101 #{Shellwords.escape(exists_error)}))).to eq("skip")
    expect(bash_status(
      "crates_status.sh",
      %(release_crate_publish_outcome no 101 #{Shellwords.escape(other)})
    )).not_to be_success
    expect(call(%(release_crate_publish_outcome no 101 #{Shellwords.escape(other)} || true))).to eq("fail")
  end
end
