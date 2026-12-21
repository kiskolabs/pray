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

      lockfile.source.each { |entry| append_source(lines, entry) }
      lockfile.package.each { |entry| append_package(lines, entry) }
      lockfile.target.each { |entry| append_target(lines, entry) }
      lockfile.managed_span.each { |entry| append_managed_span(lines, entry) }
      lockfile.provisioned.each { |entry| append_provisioned(lines, entry) }

      lines.pop while lines.last == ""
      "#{lines.join("\n")}\n"
    end

    def append_empty_collections(lines, lockfile)
      %i[source package target managed_span].each do |field|
        lines << "#{field} = []" if lockfile.public_send(field).empty?
      end
    end

    def append_source(lines, entry)
      lines << "[[source]]"
      lines << %(name = "#{escape_string(entry.name)}")
      lines << %(kind = "#{escape_string(entry.kind)}")
      lines << %(url = "#{escape_string(entry.url)}")
      lines << %(revision = "#{escape_string(entry.revision)}") if entry.revision
      lines << %(host_key_fingerprint = "#{escape_string(entry.host_key_fingerprint)}") if entry.host_key_fingerprint
      lines << ""
    end

    def append_package(lines, entry)
      lines << "[[package]]"
      lines << %(name = "#{escape_string(entry.name)}")
      lines << %(version = "#{escape_string(entry.version)}")
      lines << %(source = "#{escape_string(entry.source)}") unless entry.source.nil?
      lines << %(path = "#{escape_string(entry.path)}")
      lines << %(tree_hash = "#{escape_string(entry.tree_hash)}")
      lines << %(artifact_hash = "#{escape_string(entry.artifact_hash)}")
      lines << %(artifact = "#{escape_string(entry.artifact)}")
      lines << "exports = #{format_string_array(entry.exports)}"
      lines << "dependencies = #{format_string_array(entry.dependencies)}"
      lines << %(signer_fingerprint = "#{escape_string(entry.signer_fingerprint)}") if entry.signer_fingerprint
      if entry.git_upstream
        lines.concat(["", "[package.git_upstream]"])
        entry.git_upstream.each_pair { |key, value| append_scalar(lines, key, value) }
      end
      append_upstream(lines, entry.upstream) if entry.upstream
      lines << ""
    end

    def append_upstream(lines, entry)
      lines.concat(["", "[package.upstream]"])
      lines << %(name = "#{escape_string(entry.name)}")
      lines << %(version = "#{escape_string(entry.version)}")
      lines << %(source = "#{escape_string(entry.source)}") unless entry.source.nil?
      lines << %(tree_hash = "#{escape_string(entry.tree_hash)}")
      lines << %(artifact_hash = "#{escape_string(entry.artifact_hash)}")
    end

    def append_target(lines, entry)
      lines << "[[target]]"
      lines << %(name = "#{escape_string(entry.name)}")
      lines << "outputs = #{format_string_array(entry.outputs)}"
      lines << ""
    end

    def append_managed_span(lines, entry)
      lines << "[[managed_span]]"
      lines << %(id = "#{escape_string(entry.id)}")
      lines << %(target = "#{escape_string(entry.target)}")
      append_scalar(lines, "open_line", entry.open_line)
      append_scalar(lines, "close_line", entry.close_line)
      lines << %(ideal_checksum = "#{escape_string(entry.ideal_checksum)}")
      lines << %(package = "#{escape_string(entry.package)}")
      lines << %(export = "#{escape_string(entry.export)}")
      lines << %(source_checksum = "#{escape_string(entry.source_checksum)}")
      append_scalar(lines, "silenced", entry.silenced)
      lines << ""
    end

    def append_provisioned(lines, entry)
      lines << "[[provisioned]]"
      lines << %(path = "#{escape_string(entry.path)}")
      lines << %(content_hash = "#{escape_string(entry.content_hash)}")
      lines << %(package = "#{escape_string(entry.package)}")
      lines << %(export = "#{escape_string(entry.export)}")
      lines << ""
    end

    def append_scalar(lines, key, value)
      lines << case value
      when String
        %(#{key} = "#{escape_string(value)}")
      when Integer, TrueClass, FalseClass
        "#{key} = #{value}"
      else
        raise ArgumentError, "unsupported lockfile scalar type for #{key}"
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
