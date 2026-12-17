# frozen_string_literal: true

require "spec_helper"

RSpec.describe "release git tag helpers" do
  def call(*sources, expression)
    bash_stdout(*sources, expression)
  end

  it "normalizes tag names and classifies create skip conflict" do
    expect(call("git_tag.sh", 'release_git_tag_name "1.28.0"')).to eq("v1.28.0")
    expect(call("git_tag.sh", 'release_git_tag_name "v1.28.0"')).to eq("v1.28.0")
    expect(call("git_tag.sh", 'release_git_tag_action "" "abc"')).to eq("create")
    expect(call("git_tag.sh", 'release_git_tag_action "abc" "abc"')).to eq("skip")
    expect(call("git_tag.sh", 'release_git_tag_action "abc" "def"')).to eq("conflict")
  end

  it "builds an annotated tag message without changelog heading or list markers" do
    section = <<~SECTION
      ## 1.28.0 (2026-12-16)

      - First change.
      - Second change.
    SECTION
    message = call(
      "git_tag.sh",
      %(release_git_tag_message "1.28.0" #{Shellwords.escape(section)})
    )
    expect(message.lines.first.chomp).to eq("pray 1.28.0")
    expect(message).to include("First change.")
    expect(message).to include("Second change.")
    expect(message).not_to include("## 1.28.0")
    expect(message).not_to match(/^- /)
  end

  it "asserts local tag commits with a stubbed lookup" do
    stub = <<~BASH
      release_git_tag_local_commit() {
        case "$1" in
          v1.28.0) printf 'abc\\n' ;;
          *) printf '\\n' ;;
        esac
      }
    BASH
    expect(bash_status(
      "git_tag.sh",
      "#{stub}\nrelease_assert_git_tag_commit \"v1.28.0\" \"abc\""
    )).to be_success
    expect(bash_status(
      "git_tag.sh",
      "#{stub}\nrelease_assert_git_tag_commit \"v1.28.0\" \"def\""
    )).not_to be_success
    expect(bash_status(
      "git_tag.sh",
      "#{stub}\nrelease_assert_git_tag_commit \"v9.9.9\" \"abc\""
    )).not_to be_success
  end

  it "orders github push URLs before mirrors and classifies hosts" do
    expect(bash_status(
      "git_remote.sh",
      'release_git_url_is_github "https://github.com/kiskolabs/pray.git"'
    )).to be_success
    expect(bash_status(
      "git_remote.sh",
      'release_git_url_is_github "git@github.com:kiskolabs/pray.git"'
    )).to be_success
    expect(bash_status(
      "git_remote.sh",
      'release_git_url_is_github "git@gitlab.com:amkisko/pray.git"'
    )).not_to be_success

    ordered = call("git_remote.sh", <<~'BASH')
      printf '%s\n' \
        "git@gitlab.com:amkisko/pray.git" \
        "https://github.com/kiskolabs/pray.git" \
        "git@github.com:kiskolabs/pray.git" |
        release_git_order_tag_push_urls
    BASH
    expect(ordered).to eq(<<~ORDERED.chomp)
      https://github.com/kiskolabs/pray.git
      git@github.com:kiskolabs/pray.git
      git@gitlab.com:amkisko/pray.git
    ORDERED
  end

  it "requires github push success and treats mirrors as best-effort" do
    body = <<~'BASH'
      pushed=()
      release_git_push_ref() {
        pushed+=("$1|$2")
        case "$1" in
          *gitlab.com*) return 1 ;;
          *) return 0 ;;
        esac
      }
      release_git_list_push_urls() {
        printf '%s\n' \
          "git@gitlab.com:amkisko/pray.git" \
          "https://github.com/kiskolabs/pray.git"
      }
      release_git_push_tag_to_remote "origin" "v1.29.0" >/dev/null 2>&1 || exit 1
      printf '%s\n' "${pushed[@]}"
    BASH
    expect(call("git_remote.sh", body)).to eq(<<~PUSHED.chomp)
      https://github.com/kiskolabs/pray.git|v1.29.0
      git@gitlab.com:amkisko/pray.git|v1.29.0
    PUSHED

    fail_github = <<~'BASH'
      pushed=()
      release_git_push_ref() {
        pushed+=("$1|$2")
        return 1
      }
      release_git_list_push_urls() {
        printf '%s\n' \
          "git@gitlab.com:amkisko/pray.git" \
          "https://github.com/kiskolabs/pray.git"
      }
      release_git_push_tag_to_remote "origin" "v1.29.0" >/dev/null 2>&1 && exit 1
      printf '%s\n' "${#pushed[@]}"
    BASH
    expect(call("git_remote.sh", fail_github)).to eq("1")

    non_github = <<~'BASH'
      pushed=()
      release_git_list_push_urls() {
        printf '%s\n' "git@gitlab.com:amkisko/pray.git"
      }
      release_git_push_ref() {
        pushed+=("$1|$2")
        return 0
      }
      release_git_push_tag_to_remote "origin" "v1.29.0" >/dev/null 2>&1 || exit 1
      printf '%s\n' "${pushed[0]}"
    BASH
    expect(call("git_remote.sh", non_github)).to eq("git@gitlab.com:amkisko/pray.git|v1.29.0")
  end
end
