# frozen_string_literal: true

require "json"
require_relative "session"
require_relative "ssh_agent"

module Pray
  module AuthClient
    module_function

    def login_with_passkey(server_url, credential_id, private_key_path, session_root, email:)
      challenge = post_json(
        "#{trim_slash(server_url)}/v1/auth/passkeys/challenge",
        {"credential_id" => credential_id}
      )
      key = Ed25519.load_key(private_key_path)
      signature = Ed25519.sign(key, challenge["challenge"].to_s)
      response = post_json(
        "#{trim_slash(server_url)}/v1/auth/passkeys/login",
        {
          "credential_id" => credential_id,
          "challenge_id" => challenge["challenge_id"],
          "signature" => signature
        }
      )
      persist_login(server_url, response, email, "passkey", nil, session_root)
    end

    def login_with_ssh_agent(server_url, public_key_path, session_root, email:)
      public_key = File.read(public_key_path).strip
      challenge = post_json(
        "#{trim_slash(server_url)}/v1/auth/ssh-keys/challenge",
        {"public_key" => public_key}
      )
      signature = SshAgent.sign(public_key, challenge["challenge"].to_s)
      response = post_json(
        "#{trim_slash(server_url)}/v1/auth/ssh-keys/login",
        {
          "public_key" => public_key,
          "challenge_id" => challenge["challenge_id"],
          "signature" => signature
        }
      )
      persist_login(
        server_url, response, email, "ssh_key", challenge["fingerprint"], session_root
      )
    end

    def persist_login(server_url, response, email, kind, fingerprint, session_root)
      response_email = response["email"].to_s
      unless response_email == email
        raise Error.resolution(
          "login email mismatch: expected #{email}, got #{response_email}"
        )
      end

      Session.persist(
        session_root,
        SessionFile.new(
          server_url: server_url,
          email: response_email,
          token: response["token"].to_s,
          kind: kind,
          signer_fingerprint: fingerprint
        )
      )
    end

    def post_json(url, body)
      response = Registry.http_post(url, "application/json", JSON.generate(body))
      JSON.parse(response)
    rescue JSON::ParserError => error
      raise Error.parse("auth response", error.message)
    end

    def trim_slash(value)
      value.to_s.sub(%r{/+\z}, "")
    end
  end
end
