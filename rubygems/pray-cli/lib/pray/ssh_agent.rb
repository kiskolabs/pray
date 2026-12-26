# frozen_string_literal: true

require "socket"
require_relative "ed25519"

module Pray
  module SshAgent
    module_function

    # SSH_AGENT_SIGN_RESPONSE contains exactly one Ed25519 signature blob.
    SIGNATURE_PREFIX = [11, "ssh-ed25519", 64].pack("Na*N").freeze
    SIGNATURE_SIZE = SIGNATURE_PREFIX.bytesize + 64
    RESPONSE_SIZE = 1 + 4 + SIGNATURE_SIZE

    def sign(public_key, message)
      agent_socket = ENV["SSH_AUTH_SOCK"]
      raise Error.unsupported("SSH_AUTH_SOCK is not set") if agent_socket.to_s.empty?

      blob = Ed25519.ssh_blob(public_key)
      # SSH_AGENTC_SIGN_REQUEST with two SSH strings and zero flags.
      request = [13, blob.bytesize, blob, message.bytesize, message, 0].pack("CNa*Na*N")
      UNIXSocket.open(agent_socket) do |stream|
        stream.write([request.bytesize].pack("N") + request)
        length = stream.read(4)&.unpack1("N")
        raise Error.resolution("invalid ssh agent response length") unless length&.between?(1, RESPONSE_SIZE)

        response = stream.read(length)
        raise Error.resolution("truncated ssh agent response") unless response&.bytesize == length

        type, size, signature = response.unpack("CNa*")
        raise Error.resolution("ssh agent returned unexpected message type: #{type}") unless type == 14
        raise Error.resolution("invalid ssh signature size") unless size == SIGNATURE_SIZE

        parse_ssh_signature_blob(signature)
      end
    end

    def parse_ssh_ed25519_public_key(public_key)
      Ed25519.ssh_blob(public_key).byteslice(-32, 32)
    end

    def parse_ssh_signature_blob(signature_blob)
      unless signature_blob.bytesize == SIGNATURE_SIZE && signature_blob.start_with?(SIGNATURE_PREFIX)
        raise Error.integrity("invalid Ed25519 signature from ssh agent")
      end

      Base64.strict_encode64(signature_blob.byteslice(-64, 64))
    end
  end
end
