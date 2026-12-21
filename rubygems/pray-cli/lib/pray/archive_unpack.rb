# frozen_string_literal: true

require "open3"
require "tempfile"
require "fileutils"
require "find"
require_relative "path_safety"
require_relative "resource_limits"
require_relative "tar_validation"

module Pray
  module ArchiveUnpack
    module_function

    def unpack_praypkg(artifact_bytes, output_directory)
      if artifact_bytes.bytesize > ResourceLimits::MAX_ARCHIVE_TOTAL_BYTES
        raise Error.integrity(
          "package archive exceeds #{ResourceLimits::MAX_ARCHIVE_TOTAL_BYTES} bytes"
        )
      end

      Tempfile.create("pray-unpack", binmode: true) do |file|
        decompress_zstd(artifact_bytes, file)
        file.rewind
        TarValidation.extract!(file, output_directory)
      end
      reject_unsafe_extracted_tree!(output_directory)
    rescue SystemCallError => error
      raise Error.io(error)
    end

    def with_binary_process_encoding
      previous = Encoding.default_internal
      verbose = $VERBOSE
      $VERBOSE = nil
      Encoding.default_internal = nil
      yield
    ensure
      Encoding.default_internal = previous
      $VERBOSE = verbose
    end

    def decompress_zstd(artifact_bytes, file)
      limit = ResourceLimits::MAX_ARCHIVE_TOTAL_BYTES
      Open3.popen2("zstd", "-d", "-q", "-c", err: File::NULL) do |input, output, child|
        writer = Thread.new do # rubocop:disable ThreadSafety/NewThread
          input.binmode.write(artifact_bytes)
        rescue Errno::EPIPE
          nil
        ensure
          input.close
        end
        if IO.copy_stream(output.binmode, file, limit + 1) > limit
          raise Error.integrity("package archive exceeds #{limit} decompressed bytes")
        end
        writer.value
        raise Error.integrity("invalid compressed package archive") unless child.value.success?
      ensure
        output.close
        writer&.join
      end
    rescue Errno::ENOENT
      raise Error.unsupported("zstd is required to unpack package archives")
    end

    def reject_unsafe_extracted_tree!(output_directory)
      Find.find(output_directory) do |path|
        next if path == output_directory
        next if File.directory?(path)

        if File.symlink?(path)
          raise Error.integrity("unsupported package archive entry type")
        end
        unless PathSafety.path_under_root?(output_directory, path)
          raise Error.integrity("package path escapes package root: #{path}")
        end
      end
    end
  end
end
