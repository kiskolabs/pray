# frozen_string_literal: true

require "spec_helper"

RSpec.describe "release registry status helpers" do
  def call(expression)
    bash_stdout("registry_status.sh", expression)
  end

  it "treats HTTP 200 as published and other statuses as missing" do
    expect(bash_status("registry_status.sh", 'release_http_ok "200"')).to be_success
    expect(bash_status("registry_status.sh", 'release_http_ok "404"')).not_to be_success
    expect(bash_status("registry_status.sh", 'release_http_ok "000"')).not_to be_success
  end

  it "detects npm already-published errors and ignores OTP failures" do
    npm_exists = <<~MSG
      npm error code E403
      npm error 403 403 Forbidden - PUT https://registry.npmjs.org/pray-cli - You cannot publish over the previously published versions: 1.23.0.
    MSG
    npm_conflict = <<~MSG
      npm error code EPUBLISHCONFLICT
      npm error EPUBLISHCONFLICT Unable to publish overlapping ranges.
    MSG
    npm_staged = <<~MSG
      npm error code E409
      npm error 409 Conflict - PUT https://registry.npmjs.org/pray-core - Cannot publish over previously staged version "1.24.0".
    MSG
    npm_other = <<~MSG
      npm error code EOTP
      npm error This operation requires a one-time password
    MSG
    expect(bash_status("registry_status.sh", %(release_npm_already_exists #{Shellwords.escape(npm_exists)}))).to be_success
    expect(bash_status("registry_status.sh", %(release_npm_already_exists #{Shellwords.escape(npm_conflict)}))).to be_success
    expect(bash_status("registry_status.sh", %(release_npm_already_exists #{Shellwords.escape(npm_staged)}))).to be_success
    expect(bash_status("registry_status.sh", %(release_npm_already_exists #{Shellwords.escape(npm_other)}))).not_to be_success
  end

  it "detects RubyGems and jsr already-published messages" do
    gem_exists = "ERROR:  Yanking or push of gem versions is not allowed. Repushing of gem versions is not allowed."
    gem_other = "ERROR:  While executing gem ... (Gem::OperationNotSupportedError)\n    Pushing to https://rubygems.org/ failed"
    jsr_exists = "Warning: Skipping, already published @kiskolabs/pray-core@1.23.0"
    jsr_duplicate = "error: Failed to publish @kiskolabs/pray-core at 1.23.0: duplicateVersionPublish"
    jsr_other = "error: No means to authenticate. Pass a token to `--token`."
    expect(bash_status("registry_status.sh", %(release_rubygems_already_exists #{Shellwords.escape(gem_exists)}))).to be_success
    expect(bash_status("registry_status.sh", %(release_rubygems_already_exists #{Shellwords.escape(gem_other)}))).not_to be_success
    expect(bash_status("registry_status.sh", %(release_jsr_already_exists #{Shellwords.escape(jsr_exists)}))).to be_success
    expect(bash_status("registry_status.sh", %(release_jsr_already_exists #{Shellwords.escape(jsr_duplicate)}))).to be_success
    expect(bash_status("registry_status.sh", %(release_jsr_already_exists #{Shellwords.escape(jsr_other)}))).not_to be_success
  end

  it "maps publish outcomes across npm, RubyGems, and jsr detectors" do
    npm_exists = "You cannot publish over the previously published versions: 1.23.0."
    npm_other = "npm error code EOTP"
    gem_exists = "Repushing of gem versions is not allowed."
    jsr_duplicate = "duplicateVersionPublish"
    expect(call('release_publish_outcome yes 0 release_npm_already_exists ""')).to eq("skip")
    expect(call('release_publish_outcome no 0 release_npm_already_exists "Uploading"')).to eq("ok")
    expect(call(%(release_publish_outcome no 1 release_npm_already_exists #{Shellwords.escape(npm_exists)}))).to eq("skip")
    expect(bash_status(
      "registry_status.sh",
      %(release_publish_outcome no 1 release_npm_already_exists #{Shellwords.escape(npm_other)})
    )).not_to be_success
    expect(call(%(release_publish_outcome no 1 release_npm_already_exists #{Shellwords.escape(npm_other)} || true))).to eq("fail")
    expect(call(%(release_publish_outcome no 1 release_rubygems_already_exists #{Shellwords.escape(gem_exists)}))).to eq("skip")
    expect(call(%(release_publish_outcome no 1 release_jsr_already_exists #{Shellwords.escape(jsr_duplicate)}))).to eq("skip")
  end
end
