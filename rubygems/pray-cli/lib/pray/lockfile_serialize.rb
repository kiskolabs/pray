# frozen_string_literal: true

module Pray
  module LockfileSerialize
    module_function

    def lockfile_to_toml(lockfile)
      serialize_lockfile_text(lockfile.canonicalized)
    end

    def serialize_lockfile_text(lockfile)
      lines = [
        "prayfile_lock = #{format_string(lockfile.prayfile_lock)}",
        "spec = #{format_string(lockfile.spec)}",
        "generated_by = #{format_string(lockfile.generated_by)}",
        "manifest_hash = #{format_string(lockfile.manifest_hash)}"
      ]
      lines << "environment = #{format_string(lockfile.environment)}" if lockfile.environment
      append_empty_collections(lines, lockfile)
      lines << ""

      lockfile.source.each { |entry| append_section(lines, format_source(entry)) }
      lockfile.package.each { |entry| append_section(lines, format_package(entry)) }
      lockfile.target.each { |entry| append_section(lines, format_target(entry)) }
      lockfile.managed_span.each { |entry| append_section(lines, format_managed_span(entry)) }
      lockfile.provisioned.each { |entry| append_section(lines, format_provisioned(entry)) }

      lines.pop while lines.last == ""
      "#{lines.join("\n")}\n"
    end

    def validate_header(data)
      %w[prayfile_lock spec generated_by manifest_hash].each do |field|
        unless data[field].is_a?(String) && !data[field].empty?
          raise Error.parse("lockfile", "#{field} must be a nonempty string")
        end
      end
    end

    def validate_records(data, complete)
      validate_header(data) if complete
      %w[source package target managed_span provisioned].each do |field|
        rows = data[field]
        next if rows.nil? && (!complete || field == "provisioned")

        unless rows.is_a?(Array) && rows.all?(Hash)
          raise Error.parse("lockfile", "#{field} must be an array of tables")
        end
      end
      %w[upstream git_upstream].each do |field|
        if data["package"]&.any? { |package| package.key?(field) && !package[field].is_a?(Hash) }
          raise Error.parse("lockfile", "package.#{field} must be a table")
        end
      end
    end

    def append_empty_collections(lines, lockfile)
      %i[source package target managed_span].each do |field|
        lines << "#{field} = []" if lockfile.public_send(field).empty?
      end
    end

    def append_section(lines, section_lines)
      return if section_lines.empty?

      lines.concat(section_lines) << ""
    end

    def format_source(entry)
      lines = ["[[source]]"]
      scalars = [
        ["name", entry.name],
        ["kind", entry.kind],
        ["url", entry.url]
      ]
      scalars << ["revision", entry.revision] if entry.revision
      scalars << ["host_key_fingerprint", entry.host_key_fingerprint] if entry.host_key_fingerprint
      append_scalars(lines, scalars)
      lines
    end

    def format_package(entry)
      lines = ["[[package]]"]
      scalars = [
        ["name", entry.name],
        ["version", entry.version]
      ]
      scalars << ["source", entry.source] unless entry.source.nil?
      scalars.concat(
        [
          ["path", entry.path],
          ["tree_hash", entry.tree_hash],
          ["artifact_hash", entry.artifact_hash],
          ["artifact", entry.artifact]
        ]
      )
      append_scalars(lines, scalars)
      lines << "exports = #{format_string_array(entry.exports)}"
      lines << "dependencies = #{format_string_array(entry.dependencies)}"
      lines << "signer_fingerprint = #{format_string(entry.signer_fingerprint)}" if entry.signer_fingerprint
      if entry.git_upstream
        lines.concat(["", "[package.git_upstream]"])
        append_scalars(lines, entry.git_upstream.to_h.transform_keys(&:to_s).to_a)
      end
      if entry.upstream
        lines << ""
        lines << "[package.upstream]"
        append_scalars(
          lines,
          [
            ["name", entry.upstream.name],
            ["version", entry.upstream.version]
          ].tap do |scalars|
            scalars << ["source", entry.upstream.source] unless entry.upstream.source.nil?
            scalars.concat(
              [
                ["tree_hash", entry.upstream.tree_hash],
                ["artifact_hash", entry.upstream.artifact_hash]
              ]
            )
          end
        )
      end
      lines
    end

    def format_target(entry)
      lines = ["[[target]]"]
      append_scalars(lines, [["name", entry.name]])
      lines << "outputs = #{format_string_array(entry.outputs)}"
      lines
    end

    def format_managed_span(entry)
      lines = ["[[managed_span]]"]
      append_scalars(
        lines,
        [
          ["id", entry.id],
          ["target", entry.target],
          ["open_line", entry.open_line],
          ["close_line", entry.close_line],
          ["ideal_checksum", entry.ideal_checksum],
          ["package", entry.package],
          ["export", entry.export],
          ["source_checksum", entry.source_checksum],
          ["silenced", entry.silenced]
        ]
      )
      lines
    end

    def format_provisioned(entry)
      lines = ["[[provisioned]]"]
      append_scalars(
        lines,
        [
          ["path", entry.path],
          ["content_hash", entry.content_hash],
          ["package", entry.package],
          ["export", entry.export]
        ]
      )
      lines
    end

    def append_scalars(lines, entries)
      entries.each do |key, value|
        lines << case value
        when String
          "#{key} = #{format_string(value)}"
        when Integer
          "#{key} = #{value}"
        when TrueClass, FalseClass
          "#{key} = #{value}"
        else
          raise ArgumentError, "unsupported lockfile scalar type for #{key}"
        end
      end
    end

    def format_string(value)
      return "\"#{value}\"" unless value.match?(/[\x00-\x1f"\\\x7f]/)

      escapes = {8 => "\\b", 9 => "\\t", 10 => "\\n", 12 => "\\f", 13 => "\\r", 34 => "\\\"", 92 => "\\\\"}
      escaped = value.each_codepoint.map do |codepoint|
        escapes.fetch(codepoint) do
          (codepoint < 32 || codepoint == 127) ? format("\\u%04X", codepoint) : codepoint.chr(Encoding::UTF_8)
        end
      end.join
      "\"#{escaped}\""
    end

    def format_string_array(values)
      return "[]" if values.empty?
      return "[#{format_string(values.first)}]" if values.length == 1

      items = values.map { |value| "    #{format_string(value)}" }.join(",\n")
      "[\n#{items},\n]"
    end
  end
end
