# frozen_string_literal: true

require "json"
require "uri"
require "fileutils"
require "pathname"
require "date"
require "time"
require_relative "path_safety"
require_relative "http_body"
require_relative "registry_paths"
require_relative "registry_http_cache"
require_relative "registry_selection"
require_relative "git_materialize"

module Pray
  RegistryPackageVersion = Struct.new(
    :version, :artifact, :artifact_hash, :tree_hash, :yanked, :targets, :exports,
    :signer, :signer_fingerprint, :signer_public_key, :published_at, :signature, :derived_metadata,
    :license, :homepage, :source_code_uri, :changelog_uri
  ) do
    def initialize(yanked: false, targets: [], exports: [], **fields)
      super(**fields, yanked: yanked, targets: targets, exports: exports)
    end
  end

  RegistryPackageMetadata = Struct.new(:name, :versions) do
    def initialize(name: nil, versions: [])
      super
    end
  end

  RegistryPackageResolution = Struct.new(
    :root, :signer_fingerprint, :registry_latest_version, :artifact_hash
  )

  module Registry
    extend RegistryIntegrity

    module_function

    def resolve_registry_package_root(project_root, source_url, declaration, preferred_version: nil, offline: false, strict: false)
      if local_source?(source_url)
        return resolve_local_registry_package_root(
          project_root,
          source_url,
          RegistryPaths.local_registry_root(project_root, source_url),
          declaration,
          preferred_version: preferred_version,
          strict: strict,
          offline: offline
        )
      end

      metadata = fetch_package_metadata(source_url, declaration.name, offline: offline)
      resolve_selected(project_root, source_url, declaration, metadata, preferred_version, strict, offline) do |artifact|
        read_artifact_bytes(source_url, artifact)
      end
    end

    def resolve_local_registry_package_root(project_root, source_key, source_root, declaration, preferred_version: nil, offline: false, strict: false)
      metadata_path = registry_metadata_path(source_root, declaration.name)
      detached = !File.exist?(source_root)
      saved, archive = snapshot(project_root, source_key, declaration.name, preferred_version) if offline || detached
      saved = nil unless detached
      unless File.exist?(metadata_path) || saved
        raise Error.resolution(
          "package #{declaration.name} not found in distribution #{source_root.inspect}. " \
          "Missing #{metadata_path}. Check the package name, version constraint `#{declaration.constraint}`, " \
          "and that the source publishes registry metadata."
        )
      end

      metadata = saved || parse_metadata(File.read(metadata_path, encoding: "UTF-8"))
      resolve_selected(project_root, source_key, declaration, metadata, preferred_version, strict, offline, archive) do |artifact|
        read_local_artifact_bytes(source_root, artifact, offline: offline)
      end
    end

    def resolve_selected(project_root, source_key, declaration, metadata, preferred_version, strict, offline, archive = nil)
      selected = select_package_version(metadata, declaration.constraint, preferred_version, strict: strict)
      require_integrity_fields!(declaration.name, selected)
      Trust.enforce_registry_rule!(source_key, selected)
      cache_directory = local_package_directory(project_root, source_key, declaration, selected, offline && !archive)

      unless cache_ready?(cache_directory, selected)
        raise Error.resolution(offline_package_error(declaration.name, selected.version)) if offline && !archive

        RegistryInstall.install_artifact_to_cache(
          cache_directory, declaration, selected, archive || yield(selected.artifact), source_url: source_key
        )
      end

      RegistryPackageResolution.new(
        root: cache_directory,
        signer_fingerprint: selected.signer_fingerprint,
        artifact_hash: selected.artifact_hash,
        registry_latest_version: registry_latest_version_label(metadata)
      )
    end

    def fetch_package_metadata(source_url, package_name, offline: false)
      if local_source?(source_url)
        metadata_path = registry_metadata_path(source_url, package_name)
        return parse_metadata(File.read(metadata_path, encoding: "UTF-8"))
      end

      RegistryHttpCache.fetch_package_metadata(source_url, package_name, offline: offline)
    end

    def parse_metadata(text)
      data = JSON.parse(text)
      RegistryPackageMetadata.new(
        name: data["name"],
        versions: Array(data["versions"]).map { |entry| version_from_hash(entry) }
      )
    end

    def version_from_hash(entry)
      fields = entry.slice(*RegistryPackageVersion.members.map(&:to_s))
      fields["published_at"] = publish_timestamp_from_value(fields["published_at"]) if fields.key?("published_at")
      fields["targets"] ||= []
      fields["exports"] ||= []
      fields["yanked"] ||= false
      RegistryPackageVersion.new(**fields.transform_keys(&:to_sym))
    end

    def publish_timestamp_from_value(value)
      timestamp = case value
      when nil then return nil
      when Integer then value
      when String
        if value.match?(/\A\d+\z/)
          value.to_i
        elsif value.match?(/\A\d{4}-\d\d-\d\dT(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d+)?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)\z/)
          year, month, day = value[0, 10].split("-").map(&:to_i)
          Time.iso8601(value).to_i if Date.valid_date?(year, month, day, Date::GREGORIAN)
        end
      end
      unless timestamp&.between?(0, 253_402_300_799)
        raise Error.integrity("registry published_at must be whole UTC Unix seconds")
      end

      timestamp
    rescue ArgumentError
      raise Error.integrity("registry published_at must be whole UTC Unix seconds")
    end

    def read_local_artifact_bytes(source_root, artifact, offline: false)
      GitMaterialize.read_local_artifact_bytes(source_root, artifact, offline: offline)
    end

    def read_artifact_bytes(source_url, artifact)
      return read_local_artifact_bytes(source_url, artifact) if local_source?(source_url)

      reject_absolute_artifact!(artifact)
      http_get(join_url(source_url, artifact))
    end

    def reject_absolute_artifact!(artifact)
      return unless artifact.match?(%r{\A[a-z][a-z0-9+.-]*:}i)

      raise Error.integrity("remote artifact path must be relative: #{artifact}")
    end

    def registry_metadata_path(source_root, package_name)
      PathSafety.reject_unsafe_package_name!(package_name)
      packages_root = PathSafety.join_under_root(source_root, "v1", "packages")
      raise Error.resolution("invalid package name: #{package_name.inspect}") unless packages_root

      metadata_path = Pathname.new(packages_root).join("#{package_name}.json").cleanpath.to_s
      unless PathSafety.path_under_root?(packages_root, metadata_path)
        raise Error.resolution("invalid package name: #{package_name.inspect}")
      end

      metadata_path
    end

    def verify_registry_signature!(declaration, selected, artifact_bytes)
      return unless selected.signature
      return Trust.verified_publisher(selected) if selected.signature.start_with?("ed25519:")

      unless selected.tree_hash
        raise Error.integrity(
          "package signature metadata incomplete for #{declaration.name} #{selected.version}"
        )
      end

      expected = registry_artifact_signature(artifact_bytes, selected.tree_hash, selected.signer, selected.signer_fingerprint)
      return if expected == selected.signature

      raise Error.integrity(
        "package signature mismatch for #{declaration.name} #{selected.version}"
      )
    end

    def registry_cache_directory(project_root, source_key, package_name, version)
      namespace, name = PathSafety.validate_registry_cache_identity!(package_name, version)
      source_hash = Hashing.sha256_hex(source_key)[0, 16]
      File.join(project_root, ".pray", "cache", "registry", namespace, name, version, source_hash)
    end

    def offline_package_error(package_name, version)
      "package #{package_name} #{version} is not cached and offline mode is enabled"
    end

    def local_source?(source_url)
      !source_url.start_with?("http://", "https://", "pray+ssh://", "ssh+pray://")
    end

    def join_url(base, path)
      URI.join(base.end_with?("/") ? base : "#{base}/", path.delete_prefix("/")).to_s
    end

    def http_get(url)
      require "net/http"
      uri = URI(url)
      bounded_http_exchange(uri, Net::HTTP::Get.new(uri), "HTTP request failed for #{UrlRedaction.redact_userinfo(url)}")
    end

    def http_put(url, content_type, body)
      require "net/http"
      send_body(Net::HTTP::Put, url, content_type, body, "upload")
    end

    def http_post(url, content_type, body)
      require "net/http"
      send_body(Net::HTTP::Post, url, content_type, body, "request")
    end

    def send_body(method, url, content_type, body, action)
      uri = URI(url)
      request = method.new(uri)
      request["Content-Type"] = content_type
      request.body = body
      bounded_http_exchange(uri, request, "HTTP #{action} failed for #{UrlRedaction.redact_userinfo(url)}")
    end
    private_class_method :send_body

    def bounded_http_exchange(uri, request, failure_message)
      body = nil
      code = nil
      success = false
      http_request(uri) do |http|
        http.request(request) do |response|
          success = response.is_a?(Net::HTTPSuccess)
          code = response.code
          body = HttpBody.read_response!(response)
        end
      end
      raise Error.resolution("#{failure_message}: #{code}") unless success

      body
    end

    def http_request(uri)
      require "net/http"
      Net::HTTP.start(
        uri.hostname,
        uri.port,
        use_ssl: uri.scheme == "https",
        open_timeout: 10,
        read_timeout: 30
      ) do |http|
        yield http
      end
    end

    def registry_artifact_signature(artifact_bytes, tree_hash, signer, fingerprint = nil)
      normalized = fingerprint.to_s.strip.upcase(:ascii)
      signer = normalized.start_with?("SHA256:", "SHA512:", "MD5:") ? normalized : signer.to_s.strip
      raise Error.integrity("package signature missing signer") if signer.empty?

      Hashing.sha256_stream { |digest| digest << artifact_bytes << "\0" << tree_hash << "\0" << signer }
    end
  end
end
