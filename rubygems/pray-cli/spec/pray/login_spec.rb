# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require "openssl"
require_relative "../support/http_fixture_server"

RSpec.describe Pray::AuthClient do
  let(:workspace) { Dir.mktmpdir("pray-login-") }
  let(:pray_home) { File.join(workspace, "user-home") }

  around do |example|
    original_home = ENV["PRAY_HOME"]
    ENV["PRAY_HOME"] = pray_home
    example.run
  ensure
    original_home ? ENV["PRAY_HOME"] = original_home : ENV.delete("PRAY_HOME")
    FileUtils.rm_rf(workspace)
  end

  it "requires a complete Ed25519 public key with no extra wire fields" do
    raw = OpenSSL::PKey.generate_key("ED25519").public_to_der.byteslice(-32, 32)
    blob = [11, "ssh-ed25519", 32, raw].pack("Na*Na*")
    parse = ->(bytes) { Pray::SshAgent.parse_ssh_ed25519_public_key("ssh-ed25519 #{Base64.strict_encode64(bytes)} fixture") }
    expect(parse.call(blob)).to eq(raw)
    expect { parse.call(blob + "extra") }.to raise_error(Pray::Error)
    expect { parse.call(blob.byteslice(0...-1)) }.to raise_error(Pray::Error)
  end

  it "refuses short Ed25519 signatures and trailing fields from the agent" do
    [63, 65].each do |size|
      signature = [11, "ssh-ed25519", size, "s" * size].pack("Na*Na*")
      expect { Pray::SshAgent.parse_ssh_signature_blob(signature) }.to raise_error(Pray::Error)
    end
    trailing = [11, "ssh-ed25519", 64, "s" * 65].pack("Na*Na*")
    expect { Pray::SshAgent.parse_ssh_signature_blob(trailing) }.to raise_error(Pray::Error)
  end

  it "sends the SSH agent the original public blob and the exact message bytes" do
    blob = [11, "ssh-ed25519", 32, "k" * 32].pack("Na*Na*")
    public_key = "ssh-ed25519 #{Base64.strict_encode64(blob)}"
    message = "ä"
    request = [13, blob.bytesize, blob, message.bytesize, message, 0].pack("CNa*Na*N")
    signed = [11, "ssh-ed25519", 64, "s" * 64].pack("Na*Na*")
    reply = [14, signed.bytesize, signed].pack("CNa*")
    input = StringIO.new([reply.bytesize].pack("N") + reply)
    sent = +"".b
    socket = double("agent")
    allow(socket).to receive(:write) { |bytes| sent << bytes }
    allow(socket).to receive(:read) { |length| input.read(length) }
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("SSH_AUTH_SOCK").and_return("fixture")
    allow(UNIXSocket).to receive(:open).with("fixture").and_yield(socket)

    expect(Pray::SshAgent.sign(public_key, message)).to eq(Base64.strict_encode64("s" * 64))
    expect(sent).to eq([request.bytesize].pack("N") + request)
  end

  it "persists a passkey session after challenge and login" do
    seed = OpenSSL::Random.random_bytes(32)
    key_path = File.join(workspace, "passkey.key")
    File.binwrite(key_path, seed)

    fixture = HttpFixtureServer.start(
      "POST /v1/auth/passkeys/challenge" => [
        "200 OK", "application/json",
        JSON.generate(
          "credential_id" => "cred-1",
          "challenge_id" => "chal-1",
          "challenge" => "login-challenge"
        )
      ],
      "POST /v1/auth/passkeys/login" => [
        "200 OK", "application/json",
        JSON.generate("email" => "dev@pray-fixture.7c3e9a1b", "token" => "tok-1")
      ]
    )

    session = described_class.login_with_passkey(
      fixture[:url], "cred-1", key_path, workspace, email: "dev@pray-fixture.7c3e9a1b"
    )
    expect(session.email).to eq("dev@pray-fixture.7c3e9a1b")
    expect(session.kind).to eq("passkey")
    session_path = File.join(pray_home, "session.json")
    expect(File.read(session_path)).to include("tok-1")
    expect(File.stat(session_path).mode & 0o777).to eq(0o600)
  ensure
    HttpFixtureServer.stop(fixture) if fixture
  end

  it "rejects login when the server email does not match" do
    seed = OpenSSL::Random.random_bytes(32)
    key_path = File.join(workspace, "passkey.key")
    File.binwrite(key_path, seed)
    fixture = HttpFixtureServer.start(
      "POST /v1/auth/passkeys/challenge" => [
        "200 OK", "application/json",
        JSON.generate(
          "credential_id" => "cred-1", "challenge_id" => "chal-1", "challenge" => "x"
        )
      ],
      "POST /v1/auth/passkeys/login" => [
        "200 OK", "application/json",
        JSON.generate("email" => "other@pray-fixture.7c3e9a1b", "token" => "tok-1")
      ]
    )

    expect do
      described_class.login_with_passkey(
        fixture[:url], "cred-1", key_path, workspace, email: "dev@pray-fixture.7c3e9a1b"
      )
    end.to raise_error(Pray::Error, /email mismatch/)
  ensure
    HttpFixtureServer.stop(fixture) if fixture
  end
end
