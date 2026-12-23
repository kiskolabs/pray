# frozen_string_literal: true

module Pray
  module LockfileSerialize
    module_function

    def lockfile_to_toml(lockfile)
      serialize_lockfile_text(lockfile.canonicalized)
    end

    def serialize_lockfile_text(lockfile)
      lines = [
        %(prayfile_lock = "#{escape_string(lockfile.prayfile_lock)}"),
        %(spec = "#{escape_string(lockfile.spec)}"),
        %(generated_by = "#{escape_string(lockfile.generated_by)}"),
        %(manifest_hash = "#{escape_string(lockfile.manifest_hash)}")
      ]
      lines << %(environment = "#{escape_string(lockfile.environment)}") if lockfile.environment
      append_empty_collections(lines, lockfile)
      lines << ""

      %i[source package target managed_span provisioned].each do |section|
        lockfile[section].each do |entry|
          lines << "[[#{section}]]"
          append_fields(lines, entry)
          lines << ""
        end
      end

      lines.pop while lines.last == ""
      "#{lines.join("\n")}\n"
    end

    def append_empty_collections(lines, lockfile)
      %i[source package target managed_span].each do |field|
        lines << "#{field} = []" if lockfile.public_send(field).empty?
      end
    end

    # Struct members are in wire order. Nested tables must follow every scalar.
    def append_fields(lines, record)
      record.each_pair do |key, value|
        case key
        when :upstream, :git_upstream
          next unless value

          lines.concat(["", "[package.#{key}]"])
          append_fields(lines, value)
        when :outputs, :exports, :dependencies
          lines << "#{key.name} = #{format_string_array(value)}"
        when :open_line, :close_line, :silenced
          unless value.is_a?(Integer) || value == true || value == false
            raise ArgumentError, "unsupported lockfile scalar type for #{key}"
          end
          lines << "#{key.name} = #{value}"
        else
          next if value.nil? && %i[revision host_key_fingerprint source signer_fingerprint].include?(key)
          lines << %(#{key.name} = "#{escape_string(value)}")
        end
      end
    end

    def escape_string(value)
      return value unless value.match?(/[\x00-\x1f"\\\x7f]/)

      escapes = {8 => "\\b", 9 => "\\t", 10 => "\\n", 12 => "\\f", 13 => "\\r", 34 => "\\\"", 92 => "\\\\"}
      value.each_codepoint.map do |codepoint|
        escapes.fetch(codepoint) do
          (codepoint < 32 || codepoint == 127) ? format("\\u%04X", codepoint) : codepoint.chr(Encoding::UTF_8)
        end
      end.join
    end

    def format_string_array(values)
      return "[]" if values.empty?
      return %(["#{escape_string(values.first)}"]) if values.length == 1

      items = values.map { |value| %(    "#{escape_string(value)}") }.join(",\n")
      "[\n#{items},\n]"
    end
  end
end
