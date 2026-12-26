# frozen_string_literal: true

# Expectations are mathematical comparisons and sets. No client code is loaded.
module Domains
  module_function

  def ranges
    triples = [0, 1, 2].repeated_permutation(3).to_a
    cases = {}
    triples.each do |candidate|
      version = candidate.join(".")
      cases[[version, "*"]] = true
      cases[[version + "-beta", "*"]] = false
      triples.each do |bound|
        exact = bound.join(".")
        major, minor = bound
        prefix = "#{major}.#{minor}"
        delta = candidate <=> bound
        cases[[version, exact]] = cases[[version, "= #{exact}"]] = delta.zero?
        cases[[version, "~> #{exact}"]] = delta >= 0 && candidate.take(2) == bound.take(2)
        cases[[version, "~> #{prefix}"]] = candidate.first == major && candidate[1] >= minor
        same_line = if major.positive?
          candidate.first == major
        elsif minor.positive?
          candidate.take(2) == bound.take(2)
        else
          candidate == bound
        end
        cases[[version, "^#{exact}"]] = delta >= 0 && same_line
        [1, 2, 3].each do |width|
          cmp = candidate.take(width) <=> bound.take(width)
          {">" => cmp > 0, ">=" => cmp >= 0, "<" => cmp < 0, "<=" => cmp <= 0}.each do |op, result|
            cases[[version, "#{op} #{bound.take(width).join(".")}"]] = result
          end
        end
        ["-alpha", "-beta", "-beta.1", ""].each do |suffix|
          relative = candidate <=> [major, minor, 0]
          cases[[version + suffix, "~> #{prefix}-beta"]] =
            candidate.first == major && (relative.positive? || (relative.zero? && suffix != "-alpha"))
        end
      end
    end
    cases
  end

  def catalogs
    # In ascending precedence. Missing rows, every order, every withdrawal mask.
    labels = %w[1.0.0 1.1.0 2.0.0-beta.1 2.0.0]
    accepted = {"*" => labels.values_at(0, 1, 3), "~> 1.0" => labels.take(2),
      "> 1.0" => labels.values_at(1, 3), "~> 2.0-beta" => labels.last(2), labels[2] => [labels[2]]}
    cases = {}
    (0..labels.length).each do |length|
      labels.permutation(length) do |order|
        [false, true].repeated_permutation(length) do |flags|
          rows = order.zip(flags)
          live = rows.reject(&:last).map(&:first)
          accepted.each do |constraint, matches|
            [nil, *labels].each do |preferred|
              keep = order.include?(preferred) && matches.include?(preferred)
              cases[[rows, constraint, preferred]] = keep ? preferred : (matches & live).last
            end
          end
        end
      end
    end
    cases
  end

  def packages(root)
    cases = {}
    bits = [false, true]
    [nil, " ", "MIT"].product([:none, :unlisted, :extra, :valid, :blank, :binary], [:none, :author, :holder],
      bits, bits, [:absent, :valid, :missing, :invalid]) do |id, terms, credit, conversion, source, notice|
      path = File.join(root, [id&.strip || "none", terms, credit, conversion, source, notice].join("-"))
      files = {"guide.md" => "Body\n"}
      files["LICENSE-MIT"] = {valid: "Terms", extra: "Terms", blank: "\u3000", binary: "A\xff".b}[terms] if
        %i[valid extra blank binary].include?(terms)
      files["NOTICE"] = (notice == :valid) ? "Credit" : "A\0" if %i[valid invalid].include?(notice)
      fields = []
      fields << "spec.license = #{id.dump}" if id
      fields << 'spec.authors = ["Team"]' if credit == :author
      fields << 'spec.copyright = "Team"' if credit == :holder
      fields << 'spec.modified = "Edited"' if conversion
      fields << 'spec.source_code_uri = "https://src.5ce91e"' if source
      fields << 'spec.notice = "NOTICE"' unless notice == :absent
      write_project(path, fields, files, terms)
      sound = id != " " && !%i[blank binary].include?(terms) && %i[absent valid].include?(notice)
      listed = %i[valid extra].include?(terms)
      ordinary = sound && (!id || listed)
      attributed = credit != :none && (!conversion || source)
      metadata = sound && id == "MIT"
      publish = metadata && attributed && listed
      strict = publish && terms == :valid
      cases[File.join(path, "Prayfile")] = [ordinary, metadata, strict, publish, metadata && attributed, strict]
    end
    cases
  end

  def write_project(path, fields, files, terms)
    Dir.mkdir(path)
    Dir.mkdir("#{path}/base")
    File.write("#{path}/Prayfile", "prayfile \"1\"\npray \"sample/base\", path: \"base\"\n")
    File.write("#{path}/base/base.prayspec", <<~SPEC)
      Package::Specification.new do |spec|
        spec.name = "sample/base"
        spec.version = "1.0.0"
        #{fields.join("\n  ")}
        spec.files = #{files.keys.inspect}
        spec.exports = { "guide" => { type: "fragment", path: "guide.md" } }
      end
    SPEC
    files.each { |name, bytes| File.binwrite("#{path}/base/#{name}", bytes) }
    File.write("#{path}/base/LICENSE", "Terms") if %i[unlisted extra].include?(terms)
  end
end
