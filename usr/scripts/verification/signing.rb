# frozen_string_literal: true

require "base64"
require "digest"
require "json"
require "openssl"
require "securerandom"
require_relative "clients"

# Only ephemeral keys in an isolated publisher home. Check the published bytes
# independently of any client's choice of verifier or trust policy.
def publish(tool, root, dist, *flags, key: nil)
  ENV["PRAY_SIGNING_KEY"] = key
  invoke(tool, root, "publish", "--root", dist, *flags, home: File.dirname(root)).first
end

def check_record(dist, key)
  file = File.join(dist, "v1/packages/sample/base.json")
  bytes = File.binread(file)
  row = JSON.parse(bytes).fetch("versions").first
  digest = "sha256:#{Digest::SHA256.file(File.join(dist, row.fetch("artifact"))).hexdigest}"
  raise "wrong archive digest" unless digest == row["artifact_hash"]
  blob = [11, "ssh-ed25519", 32, key.public_to_der.byteslice(-32, 32)].pack("Na*Na*")
  ssh = "ssh-ed25519 #{Base64.strict_encode64(blob)}"
  raise "wrong public key" unless row["signer_public_key"] == ssh
  raise "wrong fingerprint" unless row["signer_fingerprint"] == "SHA256:#{Digest::SHA256.hexdigest(ssh).upcase}"
  payload = [digest, row.fetch("tree_hash")].join("\0")
  expected = "ed25519:#{Base64.strict_encode64(key.sign(nil, payload))}"
  raise "wrong signature" unless row["signature"] == expected
  bytes
end

def check_rotation(writer, root, dist, original, path, key, base)
  legacy = "#{dist}-legacy"
  FileUtils.cp_r(dist, legacy)
  file = File.join(legacy, "v1/packages/sample/base.json")
  metadata = JSON.parse(original)
  row = metadata.fetch("versions").first
  row.delete("signer_public_key")
  identity = row.fetch("signer_fingerprint")
  artifact = File.binread(File.join(legacy, row.fetch("artifact")))
  row["signature"] = "sha256:#{Digest::SHA256.hexdigest([artifact, row.fetch("tree_hash"), identity].join("\0"))}"
  row["yanked"] = true
  row["published_at"] = 42
  prior = JSON.generate(metadata).b
  File.binwrite(file, prior)
  unless publish(writer, root, legacy, "--signing-key", path).zero? && File.binread(file) == prior
    raise "rewrote legacy fingerprint row"
  end

  if publish(writer, root, legacy, "--resign", key: path).zero?
    upgraded = JSON.parse(check_record(legacy, key)).fetch("versions").first
    raise "lost first publication or yank" unless upgraded["published_at"] == 42 && upgraded["yanked"]
  else
    raise "could not upgrade digest"
  end

  rotated = OpenSSL::PKey.generate_key("ED25519")
  next_key = File.join(base, "next")
  File.binwrite(next_key, rotated.private_to_der.byteslice(-32, 32))
  raise "ordinary key change refused" unless publish(writer, root, legacy, "--signing-key", next_key).zero?
  raise "ordinary publish changed key" unless JSON.parse(check_record(legacy, key)).fetch("versions").first == upgraded
  raise "rotation refused" unless publish(writer, root, legacy, "--resign", "--signing-key", next_key).zero?
  changed = JSON.parse(check_record(legacy, rotated)).fetch("versions").first
  raise "rotation lost metadata" unless changed["published_at"] == 42 && changed["yanked"]
end

failures = []
Dir.mktmpdir do |base|
  root = File.join(base, "project")
  FileUtils.cp_r("examples/simple-project", root)
  key = OpenSSL::PKey.generate_key("ED25519")
  path = File.join(base, "seed")
  File.binwrite(path, key.private_to_der.byteslice(-32, 32))
  bad = File.join(base, "short")
  File.binwrite(bad, SecureRandom.random_bytes(31))
  large = File.join(base, "long")
  File.binwrite(large, SecureRandom.random_bytes(33))
  TOOLS.each_key do |writer|
    ENV.delete("PRAY_SIGNING_KEY")
    missing = File.join(base, "missing-key")
    dest = File.join(base, "missing-#{writer}")
    code, out, err = invoke(writer, root, "publish", "--root", dest, "--signing-key", missing, home: base)
    failures << "#{writer} missing key accepted" if code.zero? || File.exist?(dest)
    failures << "#{writer} key path in diagnostics" if (out + err).include?(missing)
    dest = File.join(base, "bad-env-#{writer}")
    code = publish(writer, root, dest, key: bad)
    failures << "#{writer} invalid environment key" if code.zero? || File.exist?(dest)
    invalid = [
      ["--signing-key"], ["--signing-key", bad], ["--signing-key", bad, "--dry-run"],
      ["--signing-key", large], ["--resign"], ["--resign", "--signing-key", path, "--dry-run"],
      ["--resign", "--signing-key", path, "--server", "http://127.0.0.1:0"]
    ]
    invalid.each_with_index do |args, i|
      dest = File.join(base, "invalid-#{writer}-#{i}")
      code = publish(writer, root, dest, *args)
      failures << "#{writer} invalid input #{i}" if code.zero? || File.exist?(dest)
    end
    dest = File.join(base, "plan-#{writer}")
    code = publish(writer, root, dest, "--dry-run", key: path)
    failures << "#{writer} valid plan" unless code.zero? && !File.exist?(dest)
    [true, false].each do |explicit|
      dist = File.join(base, "#{writer}-#{explicit}")
      args = explicit ? ["--signing-key", path] : []
      code = publish(writer, root, dist, *args, key: explicit ? bad : path)
      raise "publish refused" unless code.zero?
      original = check_record(dist, key)
      next unless explicit

      check_rotation(writer, root, dist, original, path, key, base)

      TOOLS.each_key do |reader|
        copy = "#{dist}-#{reader}"
        FileUtils.cp_r(dist, copy)
        raise "republish refused" unless publish(reader, root, copy).zero?
        raise "catalog changed" unless check_record(copy, key) == original
        puts "#{writer} -> #{reader} unchanged signed catalog"
      rescue RuntimeError => e
        failures << "#{writer} -> #{reader} #{e.message}"
      end
    rescue RuntimeError => e
      failures << "#{writer} #{explicit ? "flag" : "environment"} #{e.message}"
    end
  end
end
abort failures.join("\n") unless failures.empty?
