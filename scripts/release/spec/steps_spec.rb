# frozen_string_literal: true

require "spec_helper"

RSpec.describe "release orchestration steps" do
  def call(expression)
    bash_stdout("steps.sh", expression)
  end

  it "lists steps in publish order" do
    expect(call("release_steps_list")).to eq(<<~STEPS.chomp)
      crates
      npm
      jsr
      rubygems
      distribution
      tag
      github
    STEPS
  end

  it "validates known steps and rejects unknown names" do
    expect(bash_status("steps.sh", 'release_steps_validate "npm"')).to be_success
    expect(bash_status("steps.sh", 'release_steps_validate "cargo"')).not_to be_success
  end

  it "selects steps for default, --from, and --only" do
    expect(bash_status("steps.sh", 'release_steps_should_run "" "" "crates"')).to be_success
    expect(bash_status("steps.sh", 'release_steps_should_run "" "" "github"')).to be_success
    expect(bash_status("steps.sh", 'release_steps_should_run "jsr" "" "crates"')).not_to be_success
    expect(bash_status("steps.sh", 'release_steps_should_run "jsr" "" "npm"')).not_to be_success
    expect(bash_status("steps.sh", 'release_steps_should_run "jsr" "" "jsr"')).to be_success
    expect(bash_status("steps.sh", 'release_steps_should_run "jsr" "" "github"')).to be_success
    expect(bash_status("steps.sh", 'release_steps_should_run "" "tag" "tag"')).to be_success
    expect(bash_status("steps.sh", 'release_steps_should_run "" "tag" "github"')).not_to be_success
    expect(bash_status("steps.sh", 'release_steps_should_run "" "tag" "crates"')).not_to be_success
    expect(bash_status("steps.sh", 'release_steps_should_run "npm" "tag" "npm"')).not_to be_success
  end

  it "builds resume hints and skipped-before lists" do
    expect(call('release_steps_resume_hint "npm"')).to eq("FROM=npm")
    expect(call('release_steps_resume_hint ""')).to eq("")
    expect(call('release_steps_skipped_before "rubygems"')).to eq("crates npm jsr")
  end
end
