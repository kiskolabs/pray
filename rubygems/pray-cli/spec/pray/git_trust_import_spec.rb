# frozen_string_literal: true

require "spec_helper"
require "pray/git_cache"

RSpec.describe "Git signer import on use" do
  around do |example|
    names = %w[PRAY_HOME PRAY_CACHE PRAY_TRUST_IMPORT PRAY_TRUST_GLOBAL PRAY_NO_INPUT GIT_CONFIG_GLOBAL]
    previous = names.to_h { |name| [name, ENV[name]] }
    Dir.mktmpdir("pray-git-trust-") do |root|
      @root = root
      ENV.update(
        "PRAY_HOME" => File.join(root, "home"), "PRAY_CACHE" => nil, "PRAY_TRUST_IMPORT" => "1",
        "PRAY_TRUST_GLOBAL" => nil, "PRAY_NO_INPUT" => "1", "GIT_CONFIG_GLOBAL" => File::NULL
      )
      @url, @signed_revision = signed_origin(root)
      example.run
    end
  ensure
    ENV.update(previous)
  end

  def signed_origin(root)
    origin = File.join(root, "origin")
    key = File.join(root, "key")
    FileUtils.mkdir_p(File.join(origin, "v1/packages"))
    File.write(File.join(origin, "v1/packages/sample.json"), "{}")
    expect(system("ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", key)).to be(true)
    @fingerprint = IO.popen(["ssh-keygen", "-lf", "#{key}.pub"], &:read).split.fetch(1)
    GitCatalogFixture.run_git(origin, "init", "--template=", "-b", "main")
    GitCatalogFixture.run_git(origin, "add", "-A")
    GitCatalogFixture.run_git(
      origin, "-c", "gpg.format=ssh", "-c", "gpg.ssh.program=ssh-keygen",
      "-c", "user.signingkey=#{key}", "commit", "-S", "-m", "signed"
    )
    revision = GitCatalogFixture.run_git(origin, "rev-parse", "HEAD").strip
    File.write(File.join(origin, "later"), "unsigned")
    GitCatalogFixture.commit_all(origin, "unsigned head")
    ["file://#{origin}", revision]
  end

  def resolve
    Pray::GitCache.ensure_git_repository(
      @root, @url, refresh: false, pinned_revision: @signed_revision, sparse_subdir: nil
    )
  end

  it "requires consent before materializing the selected signed revision with --no-input" do
    expect { resolve }.to raise_error(Pray::Error, /--trust requires interactive consent/)
    expect(File.exist?(Pray::GitCache.git_source_cache_directory(@root, @url))).to be(false)
    expect(Pray::Trust.load_policy).to be_nil
  end

  it "imports into the selected scope and skips a second prompt for the same signer" do
    policy_path = Pray::Trust.trust_policy_path
    FileUtils.mkdir_p(File.dirname(policy_path))
    File.write(policy_path, "[default]\nrequire_signed_packages = true\n")
    ENV["PRAY_NO_INPUT"] = nil
    allow($stdin).to receive(:tty?).and_return(true)
    allow($stderr).to receive(:tty?).and_return(true)
    allow($stderr).to receive(:print)
    allow($stdin).to receive(:gets).and_return("yes\n")
    resolve
    expect($stderr).to have_received(:print).with(include(@fingerprint))
    source_keys = Pray::Trust.load_policy.rules.fetch(0).allowed_signing_keys
    expect(source_keys).to all(start_with("SHA256:"))
    expect(source_keys).not_to be_empty
    expect(Pray::Trust.load_policy.default_rule.allowed_signing_keys).to be_empty
    expect(Pray::Trust.load_policy.default_rule.require_signed_packages).to be(true)
    expect(Pray::Trust.load_policy.rules.fetch(0).require_signed_packages).to be(true)

    ENV["PRAY_TRUST_GLOBAL"] = "1"
    resolve
    expect(Pray::Trust.load_policy.default_rule.allowed_signing_keys).to eq(source_keys)

    ENV["PRAY_NO_INPUT"] = "1"
    expect { resolve }.not_to raise_error
  end
end
