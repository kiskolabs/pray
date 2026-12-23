# frozen_string_literal: true

require "pathname"
require_relative "archive_unpack"
require_relative "hashing"
require_relative "resource_limits"
require_relative "registry_install"

module Pray
  module ResolveTarball
    module_function

    def package_root(project_root, tarball, offline:)
      resolve(project_root, tarball, offline: offline).first
    end

    def resolve(project_root, tarball, offline:)
      artifact_bytes = read_tarball_bytes(project_root, tarball, offline: offline)
      if artifact_bytes.bytesize > ResourceLimits::MAX_ARCHIVE_TOTAL_BYTES
        raise Error.integrity(
          "package archive exceeds #{ResourceLimits::MAX_ARCHIVE_TOTAL_BYTES} bytes"
        )
      end

      hash = Hashing.sha256_prefixed(artifact_bytes)
      cache_key = hash.delete_prefix("sha256:")[0, 16]
      cache_directory = File.join(project_root, ".pray", "cache", "tarball", cache_key)
      # Direct tarballs have no independent tree hash to validate a cache hit.
      RegistryInstall.replace_directory(cache_directory) do |candidate|
        ArchiveUnpack.unpack_praypkg(artifact_bytes, candidate)
        Resolve.find_prayspec_file(candidate)
      end
      [cache_directory, hash]
    end

    def read_tarball_bytes(project_root, tarball, offline:)
      if tarball.start_with?("http://", "https://")
        if offline
          raise Error.resolution(
            "tarball #{tarball} is not cached locally and offline mode is enabled"
          )
        end
        return Registry.http_get(tarball)
      end

      path = local_tarball_path(project_root, tarball)
      unless File.file?(path)
        raise Error.resolution("tarball missing at #{path}")
      end

      File.binread(path)
    end

    def local_tarball_path(project_root, tarball)
      path = tarball.delete_prefix("file://")
      Pathname.new(path).absolute? ? path : File.expand_path(path, project_root)
    end
  end
end
