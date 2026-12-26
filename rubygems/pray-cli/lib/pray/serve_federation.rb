# frozen_string_literal: true

require "json"

module Pray
  module ServeFederation
    module_function

    def discovery_response(root)
      peers = read_peers(root)
      body = {
        "spec" => "pray-federation-v1",
        "server" => {
          "name" => "pray",
          "version" => VERSION,
          "capabilities" => ["static_registry", "federation"]
        },
        "sync" => {
          "index_url" => "/v1/sync/index",
          "package_url" => "/v1/sync/package/{name}",
          "artifact_url" => "/v1/artifacts/{package}/{version}/{artifact}",
          "since_param" => "since"
        },
        "peers" => peers
      }
      Serve.ok_response("application/json", JSON.pretty_generate(body))
    end

    def index_response(root, query = nil)
      cursors = query.to_s.split("&").filter_map do |pair|
        key, value = pair.split("=", 2)
        [key, value] if %w[since replay_from].include?(key)
      end
      minimum = 0
      unless cursors.empty?
        key, value = cursors.first
        return Serve.bad_request unless cursors.one? && value&.match?(/\A[0-9]+\z/) && value.to_i < 2**63

        minimum = value.to_i + ((key == "since") ? 1 : 0)
      end
      latest = 0
      index = Publish.load_registry_index(root)
      packages = index.packages.filter_map do |name|
        PathSafety.validate_registry_cache_identity!(name, "metadata")
        metadata = Publish.load_registry_package_metadata(
          Publish.registry_metadata_path(root, name), name
        )
        return Serve.bad_request if metadata.name != name || metadata.versions.empty?

        second = metadata.versions.filter_map(&:published_at).max || 0
        latest = [latest, second].max
        next if second < minimum

        updated_at = second.to_s
        {
          "name" => name,
          "updated_at" => updated_at,
          "url" => "/v1/sync/package/#{name}"
        }
      end
      body = {
        "spec" => "prayfile-distribution-1",
        "sync_version" => latest,
        "packages" => packages
      }
      Serve.ok_response("application/json", JSON.pretty_generate(body))
    end

    def package_response(root, path)
      name = path.delete_prefix("/v1/sync/package/")
      PathSafety.validate_registry_cache_identity!(name, "metadata")
      metadata_path = Publish.registry_metadata_path(root, name)
      return Serve.not_found unless File.file?(metadata_path)

      metadata = Publish.load_registry_package_metadata(metadata_path, name)
      body = {
        "name" => metadata.name,
        "updated_at" => (metadata.versions.filter_map(&:published_at).max || 0).to_s,
        "versions" => metadata.versions.map { |version| transport_version(version) }
      }
      Serve.ok_response("application/json", JSON.pretty_generate(body))
    rescue Error
      Serve.not_found
    end

    def append_confession(root, body)
      data = JSON.parse(body)
      return Serve.bad_request unless data.is_a?(Hash) && %w[accepted rejected].include?(data["status"])
      return Serve.bad_request unless %w[package version].all? { |key| data[key].is_a?(String) && !data[key].strip.empty? }
      return Serve.bad_request unless data.values.all? { |value| value.nil? || value.is_a?(String) }
      return Serve.bad_request if data["span_id"]&.strip == ""

      SourcePath.reject_symlinks!(root, "v1/confessions.jsonl", "feedback")
      FileUtils.mkdir_p(File.join(root, "v1"))
      path = File.join(root, "v1", "confessions.jsonl")
      File.open(path, "a", 0o600) { |file| file.puts(JSON.generate(data)) }
      Serve.ok_response("application/json", JSON.generate({"status" => "ok"}))
    rescue JSON::ParserError
      Serve.bad_request
    end

    def transport_version(version)
      hash = Publish.version_to_hash(version).slice(
        "version", "artifact", "yanked", "targets", "exports", "published_at",
        "license", "homepage", "source_code_uri", "changelog_uri"
      )
      hash["artifact_hash"] = version.artifact_hash.to_s
      hash["tree_hash"] = version.tree_hash.to_s
      if version.signer || version.signer_fingerprint
        hash["publisher"] = {
          "id" => version.signer.to_s,
          "key_fingerprint" => version.signer_fingerprint.to_s
        }
      end
      if version.signature
        hash["signature"] = {
          "public_key" => version.signer.to_s,
          "signature" => version.signature,
          "value" => version.signature
        }
      end
      hash
    end

    def read_peers(root)
      path = File.join(root, "v1", "peers.json")
      return [] unless File.file?(path)

      Array(JSON.parse(File.read(path)))
    rescue JSON::ParserError
      []
    end
  end
end
