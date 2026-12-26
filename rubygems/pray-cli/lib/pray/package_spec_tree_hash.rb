# frozen_string_literal: true

require_relative "hashing"

module Pray
  class PackageSpec
    def tree_hash_for_root(root)
      validate_relative_paths!
      file_bytes = files.to_h { |file| [file, SourcePath.read(root, file, "package file")] }
      self.class.tree_hash_from_file_bytes(file_bytes)
    end

    def self.tree_hash_from_file_bytes(file_bytes)
      Hashing.sha256_stream do |digest|
        file_bytes.keys.sort.each do |path|
          digest << "file\0regular\0" << path << "\0" << Hashing.sha256_prefixed(file_bytes.fetch(path)) << "\n"
        end
      end
    end
  end
end
