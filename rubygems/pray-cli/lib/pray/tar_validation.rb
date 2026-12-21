# frozen_string_literal: true

require "fileutils"
require "stringio"
require_relative "path_safety"
require_relative "resource_limits"

module Pray
  module TarValidation
    BLOCK_BYTES = 512
    State = Struct.new(:paths, :entry_count, :total_bytes, :pending_path, keyword_init: true)

    module_function

    def extract!(bytes, output_directory)
      FileUtils.mkdir_p(output_directory)
      validate!(bytes, output_directory: output_directory)
    end

    def validate!(bytes, output_directory: nil)
      input = bytes.is_a?(String) ? StringIO.new(bytes) : bytes
      state = State.new(paths: {}, entry_count: 0, total_bytes: 0)

      while input.pos + BLOCK_BYTES <= input.size
        header = input.read(BLOCK_BYTES)
        return if header.bytes.all?(&:zero?)

        verify_checksum!(header)
        size = parse_octal(header.byteslice(124, 12), "entry size")
        data_start = input.pos
        data_end = data_start + size
        raise Error.integrity("truncated package archive entry") if data_end > input.size

        process_entry(header, input, size, state, output_directory)
        input.pos = data_end + (-size % BLOCK_BYTES)
      end
      raise Error.integrity("package archive is missing its end marker")
    end

    def process_entry(header, input, size, state, output_directory)
      type = header.byteslice(156, 1)
      if type == "x" || type == "g"
        path = pax_path(input, input.pos + size)
        state.pending_path = path if type == "x"
        return
      end
      if type == "L"
        state.pending_path = c_string(input.read(size)).delete_suffix("\n")
        return
      end

      raw_path = state.pending_path || header_path(header)
      state.pending_path = nil
      return if type == "5" && [".", "./"].include?(raw_path)

      path = PathSafety.validate_archive_member_path!(raw_path)
      return if File.basename(path).start_with?("._")
      if type == "5"
        write_extracted_directory(output_directory, path) if output_directory
        return
      end
      validate_regular_entry!(type, path, size, state)
      write_extracted_file(output_directory, path, input, size) if output_directory
    end

    def validate_regular_entry!(type, path, size, state)
      raise Error.integrity("unsupported package archive entry type") unless ["0", "\0"].include?(type)

      state.entry_count += 1
      if state.entry_count > ResourceLimits::MAX_ARCHIVE_ENTRIES
        raise Error.integrity("package archive exceeds #{ResourceLimits::MAX_ARCHIVE_ENTRIES} entries")
      end
      raise Error.integrity("duplicate package archive path: #{path}") if state.paths.key?(path)

      state.paths[path] = true
      if size > ResourceLimits::MAX_ARCHIVE_ENTRY_BYTES
        raise Error.integrity("package archive entry exceeds #{ResourceLimits::MAX_ARCHIVE_ENTRY_BYTES} bytes: #{path}")
      end
      state.total_bytes += size
      if state.total_bytes > ResourceLimits::MAX_ARCHIVE_TOTAL_BYTES
        raise Error.integrity("package archive exceeds #{ResourceLimits::MAX_ARCHIVE_TOTAL_BYTES} decompressed bytes")
      end
    end

    def write_extracted_directory(output_directory, path)
      FileUtils.mkdir_p(extracted_destination(output_directory, path))
    end

    def write_extracted_file(output_directory, path, input, size)
      destination = extracted_destination(output_directory, path)
      FileUtils.mkdir_p(File.dirname(destination))
      File.open(destination, File::WRONLY | File::CREAT | File::EXCL | File::BINARY) do |file|
        IO.copy_stream(input, file, size)
      end
    end

    def extracted_destination(output_directory, path)
      destination = File.join(output_directory, path)
      unless PathSafety.path_under_root?(output_directory, destination)
        raise Error.integrity("package path escapes package root: #{path}")
      end

      destination
    end

    def verify_checksum!(header)
      # The checksum field is eight bytes. Writers fill it differently: six octal
      # digits then NUL and space, seven digits then NUL, or space padding. Read the
      # whole field and let parse_octal strip the terminator.
      stored = parse_octal(header.byteslice(148, 8), "checksum")
      sum = 0
      header.bytes.each_with_index do |byte, index|
        sum += (index >= 148 && index < 156) ? 32 : byte
      end
      return if sum == stored

      raise Error.integrity("invalid package archive checksum")
    end

    def header_path(header)
      name = c_string(header.byteslice(0, 100))
      prefix = c_string(header.byteslice(345, 155))
      prefix.empty? ? name : "#{prefix}/#{name}"
    end

    def c_string(bytes)
      bytes.to_s.split("\0", 2).first.to_s.force_encoding(Encoding::UTF_8).tap do |text|
        raise Error.integrity("invalid package archive path encoding") unless text.valid_encoding?
      end
    end

    def parse_octal(bytes, label)
      value = c_string(bytes).strip
      raise Error.integrity("invalid package archive #{label}") unless value.match?(/\A[0-7]+\z/)

      value.to_i(8)
    end

    def pax_record_end(input, limit)
      start = input.pos
      digits = +"".b
      while input.pos < limit
        chunk = input.gets(" ", [limit - input.pos, 4096].min)
        break unless chunk

        digits << chunk.delete_suffix(" ")
        digits.sub!(/\A0+/, "")
        break if digits.bytesize > (limit - start).to_s.bytesize
        next unless chunk.end_with?(" ")
        break unless digits.match?(/\A[0-9]+\z/)

        finish = start + digits.to_i
        return finish if finish > input.pos + 1 && finish <= limit

        break
      end
      raise Error.integrity("invalid package archive pax header")
    end

    def pax_key(input, limit)
      prefix = nil
      while input.pos < limit
        chunk = input.gets("=", [limit - input.pos, 4096].min)
        break if !chunk || (!prefix && chunk == "=")

        prefix ||= chunk.byteslice(0, "GNU.sparse.".bytesize)
        return prefix if chunk.end_with?("=")
      end
      raise Error.integrity("invalid package archive pax header")
    end

    def pax_path(input, limit)
      path = nil
      while input.pos < limit
        last = pax_record_end(input, limit) - 1
        key = pax_key(input, last)
        raise Error.integrity("unsupported sparse package entry") if key == "GNU.sparse."

        if key == "path="
          path = input.read(last - input.pos).force_encoding(Encoding::UTF_8)
          raise Error.integrity("invalid package archive path encoding") unless path.valid_encoding?
        else
          input.pos = last
        end
        raise Error.integrity("invalid package archive pax header") unless input.getbyte == 10
      end
      path
    end
  end
end
