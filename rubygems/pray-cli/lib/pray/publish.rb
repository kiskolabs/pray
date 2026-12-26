# frozen_string_literal: true

require "json"
require "fileutils"
require "time"
require "tmpdir"
require_relative "terminal"

module Pray
  RegistryIndex = Struct.new(:spec, :packages) do
    def initialize(spec: "prayfile-distribution-1", packages: [])
      super
    end
  end

  module Publish
    module_function

    def publish_to_root(project, root, signer: "local", signer_fingerprint: nil, signing_key: nil, resign: false, dest_name: nil, target: nil, mode: :standard)
      project.packages.each { |package| PackageLicense.check!(package, mode, publish: true) }
      raise Error.usage("publish --resign requires a signing key") if resign && !signing_key

      root = File.expand_path(root)
      dest_name ||= root
      target ||= root
      index = load_registry_index(root)
      distribution = Distribution.read_settings(root)
      package_names = index.packages.to_set
      stats = {published: 0, unchanged: 0}

      project.packages.each do |package|
        artifact_path = registry_artifact_path(package.declaration.name, package.spec.version)
        metadata_path = registry_metadata_path(root, package.declaration.name)
        metadata = load_registry_package_metadata(metadata_path, package.declaration.name)
        existing = metadata.versions.find { |entry| entry.version == package.spec.version }
        stored_artifact = stored_package_artifact(root, artifact_path, package, existing)
        if !resign && stored_artifact && TorrentManifest.descriptor_present?(root, artifact_path, distribution) &&
            stored_publish_matches?(stored_artifact, package, existing)
          package_names << package.declaration.name
          # Intent: unchanged packages keep on-disk catalog bytes (newline, key order).
          report_unchanged(package, dest_name, target)
          stats[:unchanged] += 1
          next
        end

        archive_bytes = Archive.build_package_archive_bytes(package)
        version_entry = published_registry_package_version(
          package, signer, signer_fingerprint, archive_bytes, artifact_path, signing_key: signing_key
        )
        write_output_bytes(File.join(root, artifact_path), archive_bytes)
        TorrentManifest.write(
          root,
          name: package.declaration.name,
          version: package.spec.version,
          artifact_path: artifact_path,
          archive_bytes: archive_bytes,
          settings: distribution
        )
        preserve_existing_publish_metadata(metadata, version_entry, stored_artifact)
        metadata.versions.reject! { |entry| entry.version == version_entry.version }
        metadata.versions << version_entry
        write_registry_package_metadata(metadata_path, metadata)
        package_names << package.declaration.name
        report_published(package, dest_name, target, artifact_path)
        stats[:published] += 1
      end

      index.packages = package_names.sort
      write_registry_index(root, index)
      stats
    end

    def publish_to_server(project, server_url, signer: "local", signer_fingerprint: nil, signing_key: nil, dest_name: nil, target: nil, mode: :standard)
      project.packages.each { |package| PackageLicense.check!(package, mode, publish: true) }
      dest_name ||= server_url
      target ||= server_url
      distribution = Distribution.fetch_settings(server_url)
      stats = {published: 0, unchanged: 0}
      project.packages.each do |package|
        archive_bytes = Archive.build_package_archive_bytes(package)
        artifact_path = registry_artifact_path(package.declaration.name, package.spec.version)
        version_entry = published_registry_package_version(
          package, signer, signer_fingerprint, archive_bytes, artifact_path, signing_key: signing_key
        )
        Registry.http_put(Registry.join_url(server_url, artifact_path), "application/octet-stream", archive_bytes)
        if distribution.allows_torrent?
          Registry.http_put(
            Registry.join_url(server_url, TorrentManifest.path_for(artifact_path)),
            "application/json",
            TorrentManifest.bytes(
              name: package.declaration.name,
              version: package.spec.version,
              artifact_path: artifact_path,
              archive_bytes: archive_bytes,
              trackers: distribution.bootstrap_trackers
            )
          )
        end

        metadata = RegistryPackageMetadata.new(name: package.declaration.name, versions: [version_entry])
        Registry.http_put(
          Registry.join_url(server_url, "v1/packages/#{package.declaration.name}.json"),
          "application/json",
          JSON.pretty_generate(metadata_to_hash(metadata))
        )
        report_published(package, dest_name, target, artifact_path)
        stats[:published] += 1
      end
      stats
    end

    def report_published(package, dest_name, target, artifact_path)
      Terminal.println_stdout(
        "published #{package.declaration.name} #{package.spec.version} -> #{redact_publish_target(dest_name)} (#{redact_publish_target(target)})"
      )
      Terminal.println_verbose("  artifact #{artifact_path}")
    end

    def report_unchanged(package, dest_name, target)
      Terminal.println_stdout(
        "unchanged #{package.declaration.name} #{package.spec.version} -> #{redact_publish_target(dest_name)} (#{redact_publish_target(target)})"
      )
      Terminal.println_verbose("  skip reason: stored publish matches")
    end

    def redact_publish_target(target)
      text = target.to_s
      return text unless text.include?("://")

      scheme, remainder = text.split("://", 2)
      return text unless remainder&.include?("@")

      _userinfo, host_and_path = remainder.split("@", 2)
      "#{scheme}://***@#{host_and_path}"
    end
    private_class_method :report_published, :report_unchanged

    def published_registry_package_version(package, signer, signer_fingerprint, archive_bytes, artifact_path, signing_key: nil)
      row = RegistryPackageVersion.new(
        version: package.spec.version,
        artifact: artifact_path,
        artifact_hash: Hashing.sha256_prefixed(archive_bytes),
        tree_hash: package.tree_hash,
        yanked: false,
        targets: package.spec.targets,
        exports: package.spec.exports.keys,
        signer: signer,
        signer_fingerprint: signer_fingerprint,
        license: package.spec.license,
        homepage: package.spec.homepage,
        source_code_uri: package.spec.source_code_uri,
        changelog_uri: package.spec.changelog_uri,
        published_at: Time.now.to_i,
        derived_metadata: DerivedMetadata.from_package_root(package.root, package.spec)
      )
      if signing_key
        Ed25519.sign_package!(row, signing_key)
      else
        row.signature = Registry.registry_artifact_signature(archive_bytes, package.tree_hash, signer, signer_fingerprint)
      end
      row
    end

    def stored_package_artifact(root, artifact_path, package, existing)
      return unless existing&.artifact == artifact_path && existing.tree_hash == package.tree_hash

      stored_path = File.join(root, artifact_path)
      return unless File.file?(stored_path)

      artifact_bytes = File.binread(stored_path)
      return unless existing.artifact_hash == Hashing.sha256_prefixed(artifact_bytes)
      return unless stored_prayspec_matches?(artifact_bytes, package.root)

      artifact_bytes
    end

    # Verify the stored identity. Only --resign replaces a valid signature.
    def stored_publish_matches?(artifact_bytes, package, existing)
      return false unless existing.signature

      Registry.verify_registry_signature!(package.declaration, existing, artifact_bytes)
      true
    rescue Error
      false
    end

    def stored_prayspec_matches?(artifact_bytes, package_root)
      Dir.mktmpdir("pray-publish-check-") do |directory|
        Archive.unpack_praypkg(artifact_bytes, directory)
        stored_path = Resolve.find_prayspec_file(directory)
        current_path = Resolve.find_prayspec_file(package_root)
        File.basename(stored_path) == File.basename(current_path) &&
          File.binread(stored_path) == File.binread(current_path)
      end
    rescue Error, SystemCallError
      false
    end

    def preserve_existing_publish_metadata(metadata, version_entry, stored_artifact)
      existing = metadata.versions.find { |entry| entry.version == version_entry.version }
      return unless existing

      version_entry.yanked = existing.yanked
      version_entry.published_at = existing.published_at if stored_artifact
      version_entry.derived_metadata ||= existing.derived_metadata
    end

    def load_registry_index(root)
      path = File.join(root, "v1", "index.json")
      return RegistryIndex.new unless File.exist?(path)

      data = JSON.parse(File.read(path))
      RegistryIndex.new(spec: data["spec"], packages: data["packages"] || [])
    end

    def write_registry_index(root, index)
      path = File.join(root, "v1", "index.json")
      write_output_bytes(path, JSON.pretty_generate(index.to_h))
    end

    def load_registry_package_metadata(path, package_name)
      return Registry.parse_metadata(File.read(path, encoding: "UTF-8")) if File.exist?(path)

      RegistryPackageMetadata.new(name: package_name)
    end

    def write_registry_package_metadata(path, metadata)
      write_output_bytes(path, JSON.pretty_generate(metadata_to_hash(metadata)))
    end

    def metadata_to_hash(metadata)
      {
        "name" => metadata.name,
        "versions" => metadata.versions.map { |entry| version_to_hash(entry) }
      }
    end

    def version_to_hash(entry)
      entry.to_h.compact.transform_keys(&:to_s)
    end

    def registry_metadata_path(root, package_name)
      File.join(root, "v1", "packages", "#{package_name}.json")
    end

    def registry_artifact_path(package_name, version)
      artifact_name = "#{package_name.tr("/", "-")}-#{version}.praypkg"
      "v1/artifacts/#{package_name}/#{version}/#{artifact_name}"
    end

    def write_output_bytes(path, bytes)
      FileUtils.mkdir_p(File.dirname(path))
      File.binwrite(path, bytes)
    end
  end
end
