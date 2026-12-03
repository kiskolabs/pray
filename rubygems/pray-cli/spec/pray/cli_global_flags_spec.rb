# frozen_string_literal: true

require "spec_helper"

RSpec.describe "CLI global trust flags" do
  around do |example|
    names = %w[PRAY_HOME PRAY_USER_HOME PRAY_CACHE PRAY_TRUST_IMPORT PRAY_TRUST_GLOBAL PRAY_NO_INPUT]
    previous = names.to_h { |name| [name, ENV[name]] }
    Dir.mktmpdir("pray-cli-flags-") do |root|
      @root = root
      ENV.update(names.to_h { |name| [name, nil] })
      ENV["PRAY_HOME"] = File.join(root, "override")
      ENV["PRAY_USER_HOME"] = File.join(root, "persistent")
      Dir.chdir(root) { example.run }
    end
  ensure
    ENV.update(previous)
  end

  it "runs version with --rm" do
    expect { Pray::CLI.run(%w[--rm version]) }.to output(/pray/).to_stdout
  end

  it "copies policy and allowed signers into a private home and restores the previous home" do
    persistent = ENV.fetch("PRAY_USER_HOME")
    prior_home = ENV.fetch("PRAY_HOME")
    FileUtils.mkdir_p(File.join(persistent, "trust/allowed_signers"))
    signer = File.join(@root, "public-key")
    File.write(signer, "public key")
    File.symlink(signer, File.join(persistent, "trust/allowed_signers/sample"))
    Pray::Trust.add_allowed_signing_key("FIXTURE-KEY", home: persistent)
    ephemeral = nil
    allow(Pray::CLI).to receive(:dispatch).and_wrap_original do |dispatch, command|
      ephemeral = ENV.fetch("PRAY_HOME")
      expect(ephemeral).not_to eq(prior_home)
      copy = File.join(ephemeral, "trust/allowed_signers/sample")
      expect(File.read(copy)).to eq("public key")
      expect(File.symlink?(copy)).to be(false)
      dispatch.call(command)
    end
    expect { Pray::CLI.run(%w[trust show --rm]) }.to output(/FIXTURE-KEY/).to_stdout
    expect(File.exist?(ephemeral)).to be(false)
    expect(ENV["PRAY_HOME"]).to eq(prior_home)
  end

  it "removes the temporary home when command execution fails" do
    prior_home = ENV.fetch("PRAY_HOME")
    ephemeral = nil
    allow(Pray::CLI).to receive(:dispatch) do
      ephemeral = ENV.fetch("PRAY_HOME")
      raise Pray::Error.usage("fixture failure")
    end

    expect { Pray::CLI.run(%w[--rm version]) }.to raise_error(Pray::Error, /fixture failure/)
    expect(ephemeral).not_to eq(prior_home)
    expect(File.exist?(ephemeral)).to be(false)
    expect(ENV["PRAY_HOME"]).to eq(prior_home)
  end

  it "rejects a standalone --global and accepts it as a trust list option" do
    expect { Pray::CLI.run(%w[--global version]) }.to raise_error(Pray::Error, /--global requires --trust/)
    expect { Pray::CLI.run(%w[trust list --global]) }.to output(/scope: global/).to_stdout
  end

  it "scopes trust environment flags to the current invocation" do
    allow(Pray::CLI).to receive(:dispatch) do
      expect(ENV.values_at("PRAY_TRUST_IMPORT", "PRAY_TRUST_GLOBAL")).to eq(%w[1 1])
      raise Pray::Error.usage("fixture failure")
    end
    expect { Pray::CLI.run(%w[--trust version --global]) }.to raise_error(Pray::Error, /fixture failure/)
    expect(ENV.values_at("PRAY_TRUST_IMPORT", "PRAY_TRUST_GLOBAL")).to eq([nil, nil])
  end
end
