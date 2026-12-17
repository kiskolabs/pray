# frozen_string_literal: true

module Pray
  GitUpstream = Struct.new(:url, :path, :into, :pin_kind, :pin, keyword_init: true) do
    def fixed?
      pin_kind == "commit"
    end

    def revision
      return pin if fixed?

      "refs/#{(pin_kind == "branch") ? "heads" : "tags"}/#{pin}"
    end
  end

  LockedGitUpstream = Struct.new(:url, :path, :into, :commit, :tree_hash, keyword_init: true) do
    def check_mapping!(upstream)
      return if [url, path, into] == [upstream.url, upstream.path, upstream.into]

      raise Error.integrity("Git upstream URL or mapping differs from the lock. Initialize a new fork for the new mapping.")
    end
  end

  module GitUpstreamDeclaration
    FIELDS = %w[url path into commit tree_hash].freeze
    PINS = %w[branch tag commit rev].freeze

    module_function

    def parse(parts)
      fields = named_fields(parts)
      pins = fields.keys - %w[git path into]
      unless %w[git path into].all? { |key| fields.key?(key) } && pins.size == 1 && PINS.include?(pins.first)
        raise Error.parse("prayspec", "Git upstream requires git, path, into, and exactly one branch, tag, commit, or rev")
      end

      kind = (pins.first == "rev") ? "commit" : pins.first
      spec = GitUpstream.new(url: fields["git"], path: fields["path"], into: fields["into"], pin_kind: kind, pin: fields[pins.first])
      validate_url!(spec.url)
      validate_path!(spec.path)
      validate_path!(spec.into)
      if spec.fixed?
        validate_commit!(spec.pin)
        spec.pin = spec.pin.downcase
      elsif !valid_ref?(spec.revision)
        raise Error.parse("prayspec", "invalid Git upstream branch or tag")
      end
      spec
    end

    def named_fields(parts)
      parts.each_with_object({}) do |part, fields|
        colon = Literal.find_top_level(part, ":")
        raise Error.parse("prayspec", "Git upstream requires named arguments") unless colon

        key = part[0...colon].strip
        literal = Literal.parse_literal(part[(colon + 1)..].strip)
        raise Error.parse("prayspec", "Git upstream arguments must be strings") unless literal.kind == :string

        value = literal.value
        raise Error.parse("prayspec", "duplicate Git upstream argument #{key}") if fields.key?(key)

        fields[key] = value
      end
    end

    def from_lock_hash(entry)
      value = entry["git_upstream"]
      return unless value

      unless !entry.key?("upstream") && value.is_a?(Hash) && FIELDS.all? { |field| value[field].is_a?(String) }
        raise Error.parse("lockfile", "invalid or conflicting package.git_upstream")
      end
      validate_commit!(value["commit"])
      unless value["tree_hash"].match?(/\Asha256:[0-9a-f]{64}\z/)
        raise Error.parse("lockfile", "invalid Git upstream tree hash")
      end

      LockedGitUpstream.new(**value.slice(*FIELDS).transform_keys(&:to_sym))
    end

    def validate_path!(path)
      if path.match?(/[[:cntrl:]\\:]/) ||
          path.split("/", -1).any? { |part| ["", ".", "..", ".git"].include?(part.downcase) }
        raise Error.integrity("invalid Git upstream path #{path.inspect}")
      end

      PathSafety.validate_archive_member_path!(path)
    end

    def validate_commit!(commit)
      return if commit.match?(/\A(?:[0-9a-f]{40}|[0-9a-f]{64})\z/i)

      raise Error.integrity("Git upstream commit must be a full Git object ID")
    end

    def validate_url!(url)
      transport = url.match?(%r{\A(?:https?://|ssh://|git://|git@[^:]+:|file:///|/)}i)
      valid = transport && !url.match?(/[[:cntrl:]]/) && (!url.include?("::") || url.include?("://"))
      raise Error.parse("prayspec", "Git upstream requires a Git URL or an absolute repository path") unless valid

      if contains_url_credentials?(url)
        raise Error.parse("prayspec", "Git upstream URL must omit credentials, query, and fragment")
      end
    end

    def contains_url_credentials?(url)
      scheme, location = url.strip.split("://", 2)
      return false unless location && %w[http https ssh git].include?(scheme.downcase)

      authority = location.sub(%r{\A/+}, "").split("/", 2).first.to_s
      userinfo, separator, = authority.rpartition("@")
      location.match?(/[?#\\]/) || (!separator.empty? && (scheme.downcase != "ssh" || userinfo.include?(":")))
    end

    def valid_ref?(reference)
      !reference.match?(/[[:cntrl:] ~^:?*\[\\]/) &&
        !reference.include?("..") && !reference.include?("@{") && !reference.end_with?(".") &&
        reference.split("/", -1).none? { |part| part.empty? || part.start_with?(".") || part.end_with?(".lock") }
    end
  end
end
