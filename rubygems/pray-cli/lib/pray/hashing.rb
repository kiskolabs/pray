# frozen_string_literal: true

require "digest"

module Pray
  module Hashing
    module_function

    def sha256_stream
      digest = Digest::SHA256.new
      yield digest
      prefixed_hex_digest(digest.digest)
    end

    def sha256_hex(bytes)
      Digest::SHA256.hexdigest(bytes)
    end

    def sha256_prefixed(bytes)
      prefixed_hex_digest(Digest::SHA256.digest(bytes))
    end

    def prefixed_hex_digest(digest_bytes)
      "sha256:#{digest_bytes.unpack1("H*")}"
    end

    def marker_id(seed)
      sha256_hex(seed)[0, 8]
    end

    def normalize_line_endings(text)
      return text unless text.include?("\r")

      text.gsub("\r\n", "\n").tr("\r", "\n")
    end

    def checksum_managed_span_content(body)
      normalized = normalize_line_endings(body).chomp("")
      sha256_prefixed(normalized)
    end

    def checksum_managed_body_line_refs(body_lines)
      lines = trim_trailing_empty_lines(body_lines)
      sha256_stream do |digest|
        lines.each_with_index do |line, index|
          digest << "\n" if index.positive?
          update_line_endings_normalized(digest, line)
        end
      end
    end

    def trim_trailing_empty_lines(lines)
      trimmed = lines.dup
      while (last = trimmed.last)
        trimmed[-1] = normalize_line_endings(last).chomp("")
        break unless trimmed.last.empty?

        trimmed.pop
      end
      trimmed
    end

    def update_line_endings_normalized(digest, line)
      digest << if line.include?("\r")
        normalize_line_endings(line)
      else
        line
      end
    end
  end
end
