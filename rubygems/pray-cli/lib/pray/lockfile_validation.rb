# frozen_string_literal: true

module Pray
  module LockfileValidation
    module_function

    def validate_header(data)
      %w[prayfile_lock spec generated_by manifest_hash].each do |field|
        unless data[field].is_a?(String) && !data[field].empty?
          raise Error.parse("lockfile", "#{field} must be a nonempty string")
        end
      end
    end

    def validate_records(data, complete)
      check_evidence(data)

      validate_header(data) if complete
      optional_string(data, "environment")
      %w[source package target managed_span provisioned].each do |field|
        rows = data[field]
        next if rows.nil? && (!complete || field == "provisioned")

        unless rows.is_a?(Array) && rows.all?(Hash)
          raise Error.parse("lockfile", "#{field} must be an array of tables")
        end
        rows.each { |row| validate_fields(field, row) } if complete
        validate_identities(field, rows)
      end
      %w[upstream git_upstream].each do |field|
        if data["package"]&.any? { |package| package.key?(field) && !package[field].is_a?(Hash) }
          raise Error.parse("lockfile", "package.#{field} must be a table")
        end
      end
    end

    def check_evidence(record)
      %w[verification_record render_digest annotation_provenance].each do |key|
        raise Error.unsupported("lockfile #{key}") if record.key?(key)
      end
    end

    def validate_identities(field, rows)
      rows.each { |row| check_evidence(row) }
      if field == "package" && rows.uniq { |row| row["name"] }.size != rows.size
        raise Error.parse("lockfile", "duplicate package name")
      end
      if field == "managed_span" && rows.uniq { |row| [row["target"], row["id"]] }.size != rows.size
        raise Error.parse("lockfile", "duplicate managed marker ID in target")
      end
    end

    STRINGS = {
      "source" => %w[name kind url],
      "package" => %w[name version path tree_hash artifact_hash artifact],
      "upstream" => %w[name version tree_hash artifact_hash],
      "target" => %w[name],
      "managed_span" => %w[id target ideal_checksum package export source_checksum],
      "provisioned" => %w[path content_hash package export]
    }.freeze

    def validate_fields(section, row)
      STRINGS.fetch(section).each do |field|
        raise Error.parse("lockfile", "#{section}.#{field} must be a string") unless row[field].is_a?(String)
      end
      case section
      when "source"
        optional_string(row, "revision")
        optional_string(row, "host_key_fingerprint")
      when "package"
        optional_string(row, "source")
        optional_string(row, "signer_fingerprint")
        string_array(row, "exports")
        string_array(row, "dependencies")
        validate_fields("upstream", row["upstream"]) if row["upstream"].is_a?(Hash)
      when "upstream"
        optional_string(row, "source")
      when "target"
        string_array(row, "outputs")
      when "managed_span"
        validate_span(row)
      end
    end

    def optional_string(row, field)
      return unless row.key?(field)
      raise Error.parse("lockfile", "#{field} must be a string") unless row[field].is_a?(String)
    end

    def string_array(row, field)
      return if row[field].is_a?(Array) && row[field].all?(String)

      raise Error.parse("lockfile", "#{field} must be an array of strings")
    end

    def validate_span(row)
      raise Error.parse("lockfile", "invalid marker ID") unless row["id"].match?(/\A[a-z0-9]{8,16}\z/)

      first = row["open_line"]
      last = row["close_line"]
      unless first.is_a?(Integer) && first.positive? && last.is_a?(Integer) && last > first
        raise Error.parse("lockfile", "marker lines must start at 1 or later and close after opening")
      end
      unless row["silenced"] == true || row["silenced"] == false
        raise Error.parse("lockfile", "silenced must be a boolean")
      end
    end
  end
end
