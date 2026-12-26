# frozen_string_literal: true

module Pray
  module PackageLicense
    module_function

    def license?(file)
      file == "LICENSE" || (file.start_with?("LICENSE-") && !file.match?(%r{[/\\]}) && file[8..].match?(/[^[:space:]]/))
    end

    def document?(file)
      file == "NOTICE" || license?(file)
    end

    def invalid_document(files)
      files.each do |name, bytes|
        next unless document?(name)

        text = bytes.dup.force_encoding(Encoding::UTF_8)
        return name unless text.valid_encoding? && !text.include?("\0") && text.match?(/[^[:space:]]/)
      end
      nil
    end

    def blank?(text)
      !text&.match?(/[^[:space:]]/)
    end

    def check!(package, mode, publish: false)
      spec = package.spec
      spec.require_release_version!
      PathSafety.validate_registry_cache_identity!(package.declaration.name, spec.version) if publish
      required = publish || mode == :strict
      fail_check = ->(reason) { raise Error.manifest("#{spec.name}: #{reason}") }
      check_metadata!(spec, required, mode, &fail_check)
      check_links!(spec, &fail_check)
      if spec.notice && (spec.notice != "NOTICE" || !spec.files.include?(spec.notice))
        fail_check.call("spec.notice must point to NOTICE listed in spec.files")
      end
      if (file = package.invalid_document)
        fail_check.call("#{file} must contain nonempty UTF-8 text")
      end
      return unless mode == :strict

      Dir.each_child(package.root) do |name|
        fail_check.call("list #{name} in spec.files") if document?(name) && !spec.files.include?(name)
      end
    end

    def check_metadata!(spec, required, mode)
      if (required || mode == :metadata || spec.license) && blank?(spec.license)
        yield("set spec.license to the package license identifier")
      end
      if spec.license && mode != :metadata && !spec.files.any? { |file| license?(file) }
        yield("list LICENSE or LICENSE-* in spec.files")
      end
      return unless required

      if spec.authors.all? { |author| blank?(author) } && blank?(spec.copyright)
        yield("declare spec.authors or spec.copyright")
      end
      if converted?(spec) && blank?(spec.source_code_uri)
        yield("set spec.source_code_uri for a conversion or fork")
      end
    end

    def converted?(spec)
      spec.upstream || spec.git_upstream || spec.upstream_uri || spec.upstream_license || spec.modified
    end

    def check_links!(spec)
      %i[source_code_uri upstream_uri homepage changelog_uri].each do |field|
        uri = spec.public_send(field)
        next unless uri
        next if uri.match?(/\A[A-Za-z][A-Za-z0-9+.-]*:[^[:cntrl:][:space:]]+\z/) && !PackageRelation.uri_has_userinfo?(uri)

        yield("use an absolute URI without credentials for spec.#{field}")
      end
    end
  end
end
