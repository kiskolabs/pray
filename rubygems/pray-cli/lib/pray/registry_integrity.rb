# frozen_string_literal: true

module Pray
  module RegistryIntegrity
    RECEIPT = ".pray-artifact-hash"

    def record_artifact(root, hash)
      File.write(File.join(root, RECEIPT), hash, mode: "wx")
    end

    def validate_and_unpack(cache_directory, declaration, selected, artifact_bytes, source_url: nil)
      require_integrity_fields!(declaration.name, selected)
      artifact_hash = Hashing.sha256_prefixed(artifact_bytes)
      if artifact_hash != selected.artifact_hash
        raise Error.integrity(
          "package artifact hash mismatch for #{declaration.name} #{selected.version}"
        )
      end

      verify_registry_signature!(declaration, selected, artifact_bytes)
      Trust.verify_publisher_fingerprint!(source_url, selected) if source_url
      Archive.unpack_praypkg(artifact_bytes, cache_directory)
      spec_path = Resolve.find_prayspec_file(cache_directory)
      spec = Pray.parse_package_spec(File.read(spec_path))
      validate_package_identity!(cache_directory, declaration, selected, spec)
      actual_tree_hash = spec.tree_hash_for_root(cache_directory)
      if actual_tree_hash != selected.tree_hash
        raise Error.integrity(
          "package tree hash mismatch for #{declaration.name} #{selected.version}"
        )
      end
      record_artifact(cache_directory, artifact_hash)
    end

    def require_integrity_fields!(package_name, selected)
      %i[artifact_hash tree_hash].each do |field|
        raise Error.integrity("package #{package_name} #{selected.version} is missing #{field}") if selected[field].to_s.empty?
      end
    end

    def vendor_directory(project_root, name, version)
      PathSafety.validate_registry_cache_identity!(name, version)
      relative = File.join(".pray/vendor", name.tr("/", "-"), version)
      RenderDest.ensure_safe_destination_ancestors!(project_root, File.join(relative, "metadata.json"), relative)
      File.join(project_root, relative)
    end

    def local_package_directory(root, source, declaration, selected, offline)
      cache = registry_cache_directory(root, source, declaration.name, selected.version)
      return cache unless offline

      vendor = vendor_directory(root, declaration.name, selected.version)
      return cache unless File.directory?(vendor)

      spec = Pray.parse_package_spec(File.read(Resolve.find_prayspec_file(vendor)))
      validate_package_identity!(vendor, declaration, selected, spec)
      unless spec.tree_hash_for_root(vendor) == selected.tree_hash
        raise Error.integrity("vendored package tree hash mismatch for #{declaration.name} #{selected.version}")
      end
      Trust.verify_publisher_fingerprint!(source, selected)
      vendor
    end

    def cache_ready?(cache_directory, selected)
      return false unless File.directory?(cache_directory)
      return false unless artifact_matches?(cache_directory, selected.artifact_hash)

      spec_path = begin
        Resolve.find_prayspec_file(cache_directory)
      rescue Error, SystemCallError
        return false
      end
      text = SourcePath.read(cache_directory, File.basename(spec_path), "prayspec")
      spec = Pray.parse_package_spec(text.force_encoding(Encoding::UTF_8))
      # A missing listed file in a receipted tree is an integrity failure.
      spec.version == selected.version && !selected.tree_hash.to_s.empty? &&
        spec.tree_hash_for_root(cache_directory) == selected.tree_hash
    end

    def artifact_matches?(root, hash)
      SourcePath.read(root, RECEIPT, "archive digest") == hash
    rescue Error, SystemCallError
      false
    end

    private

    def validate_package_identity!(cache_directory, declaration, selected, spec)
      if spec.name != declaration.name
        raise Error.resolution(
          "package path #{cache_directory.inspect} declares #{spec.name.inspect}, expected #{declaration.name.inspect}"
        )
      end
      return if spec.version == selected.version

      raise Error.resolution(
        "package #{declaration.name} version #{spec.version} does not match registry version #{selected.version}"
      )
    end
  end
end
