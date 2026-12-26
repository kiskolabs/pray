# frozen_string_literal: true

require "base64"

module Pray
  module Ed25519
    module_function

    # Ed25519 OpenSSH wire prefix, SubjectPublicKeyInfo and PKCS#8 (RFC 8410).
    SSH_PREFIX = ["0000000b7373682d6564323535313900000020"].pack("H*").freeze
    PUBLIC_PREFIX = ["302a300506032b6570032100"].pack("H*").freeze
    PRIVATE_PREFIX = ["302e020100300506032b657004220420"].pack("H*").freeze

    def load_key(path)
      require "openssl"
      seed = File.binread(path, 33)
      raise Error.usage("signing key must contain 32 raw Ed25519 seed bytes") unless seed&.bytesize == 32

      OpenSSL::PKey.read(PRIVATE_PREFIX + seed)
    rescue SystemCallError
      raise Error.usage("cannot read signing key")
    rescue OpenSSL::OpenSSLError
      raise Error.unsupported("OpenSSL Ed25519 signing support is required")
    end

    def sign_package!(row, key)
      public_der = key.public_to_der
      unless public_der.start_with?(PUBLIC_PREFIX) && public_der.bytesize == PUBLIC_PREFIX.bytesize + 32
        raise Error.usage("expected an Ed25519 signing key")
      end

      encoded = Base64.strict_encode64(SSH_PREFIX + public_der.byteslice(-32, 32))
      row.signer_public_key = "ssh-ed25519 #{encoded}"
      row.signer_fingerprint = fingerprint(encoded)
      row.signature = "ed25519:#{sign(key, payload(row))}"
    end

    def sign(key, message)
      Base64.strict_encode64(key.sign(nil, message))
    rescue OpenSSL::OpenSSLError
      raise Error.integrity("Ed25519 signing failed")
    end

    def payload(row)
      [row.artifact_hash, row.tree_hash].join("\0")
    end

    def fingerprint(encoded)
      Hashing.sha256_prefixed("ssh-ed25519 #{encoded}").upcase
    end

    def ssh_blob(text)
      algorithm, encoded = text.to_s.split
      blob = Base64.strict_decode64(encoded.to_s)
      unless algorithm == "ssh-ed25519" && blob.start_with?(SSH_PREFIX) && blob.bytesize == SSH_PREFIX.bytesize + 32
        raise Error.integrity("invalid Ed25519 signing key")
      end
      blob
    rescue ArgumentError
      raise Error.integrity("invalid Ed25519 signing key")
    end

    def verified_publisher(selected)
      return unless selected.signature.to_s.start_with?("ed25519:")

      require "openssl"
      blob = ssh_blob(selected.signer_public_key)
      key = OpenSSL::PKey.read(PUBLIC_PREFIX + blob.byteslice(-32, 32))
      signature = Base64.strict_decode64(selected.signature.delete_prefix("ed25519:"))
      raise Error.integrity("package signature mismatch") unless key.verify(nil, signature, payload(selected))

      derived = fingerprint(Base64.strict_encode64(blob))
      if selected.signer_fingerprint && Trust.normalize_key(selected.signer_fingerprint) != derived
        raise Error.integrity("publisher fingerprint does not match signing key")
      end
      derived
    rescue OpenSSL::OpenSSLError, ArgumentError
      raise Error.integrity("invalid Ed25519 package signature")
    end
  end
end
