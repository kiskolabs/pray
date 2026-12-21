# frozen_string_literal: true

module Pray
  PackageExport = Struct.new(:kind, :path, :summary, :only, :except, :default_path, :inputs) do
    def initialize(kind: "fragment", path: "", summary: nil, only: [], except: [], default_path: nil, inputs: nil)
      super
    end
  end
  PackageSkill = Struct.new(:path, :summary)
  PackageTemplate = Struct.new(:path, :summary)
  PackageDependency = Struct.new(:name, :constraint, :optional)
  PackageUpstream = Struct.new(:name, :constraint, keyword_init: true)

  PackageSpec = Struct.new(
    :name, :version, :summary, :description, :authors, :maintainers, :license, :homepage,
    :source_code_uri, :changelog_uri, :prayfile_version, :files, :exports,
    :skills, :templates, :adapters, :targets, :related, :dependencies, :metadata, :upstream, :git_upstream, :types, :inputs
  ) do
    def initialize(
      name: "", version: "", summary: nil, description: nil, authors: [], maintainers: [], license: nil,
      homepage: nil, source_code_uri: nil, changelog_uri: nil, prayfile_version: nil,
      files: [], exports: {}, skills: {}, templates: {}, adapters: {}, targets: [],
      related: [], dependencies: [], metadata: {}, upstream: nil, git_upstream: nil, types: nil, inputs: nil
    )
      super
    end

    def deprecation_warnings
      keywords = []
      keywords << "spec.skills" unless skills.nil? || skills.empty?
      keywords << "skill" if (exports || {}).values.any? { |export| export.kind == "skill" }
      Manifest.new(deprecated_keywords: keywords).deprecation_warnings
    end

    def self.warn_resolved_deprecations(packages)
      seen = {}
      packages.each do |package|
        package.spec.deprecation_warnings.each do |warning|
          next if seen[warning]

          seen[warning] = true
          warn(warning)
        end
      end
    end

    def canonicalized
      dup.tap do |copy|
        copy.files = files.sort
        copy.authors = Array(authors).sort
        copy.maintainers = Array(maintainers).sort
        copy.targets = Array(targets).sort
        copy.related = PackageRelation.canonicalize(related)
        copy.dependencies = dependencies.sort_by { |dependency| [dependency.name, dependency.constraint, dependency.optional] }
      end
    end
  end

  module PackageSpecParser
    module_function

    module ParserHelpers
      include ManifestMethods::ParserHelpers

      def parse_dependency(rest, optional)
        values, keywords = parse_call(rest)
        name = string_from_value(values.first)
        constraint = values[1] ? string_from_value(values[1]) : "*"
        PackageDependency.new(
          name: name,
          constraint: constraint,
          optional: keywords["optional"]&.as_bool || optional
        )
      end

      def parse_upstream(rest)
        values, _keywords = parse_call(rest)
        name = string_from_value(values.first)
        constraint = values[1] ? string_from_value(values[1]) : "*"
        PackageUpstream.new(name: name, constraint: constraint)
      end

      def parse_exports(value)
        map = Literal.parse_literal_map(value)
        exports = {}
        map.each do |name, literal|
          entry = literal.as_map
          raise Error.parse("prayspec", "export #{name} must be a map") unless entry

          unknown = entry.keys - %w[type path summary only except default_path inputs]
          raise Error.parse("prayspec", "unknown export field #{unknown.first}") unless unknown.empty?
          inputs = entry["inputs"]&.as_array
          raise Error.parse("prayspec", "expected input list") if entry.key?("inputs") && !inputs

          exports[name] = PackageExport.new(
            inputs: inputs&.map { |item| string_from_value(item) },
            kind: map_string(entry, "type") || "fragment",
            path: map_string(entry, "path") || raise(Error.parse("prayspec", "export #{name} missing path")),
            summary: map_string(entry, "summary"),
            only: map_string_array(entry, "only"),
            except: map_string_array(entry, "except"),
            default_path: map_string(entry, "default_path")
          )
        end
        exports
      end

      def parse_skills(value)
        map = Literal.parse_literal_map(value)
        map.transform_values do |literal|
          entry = literal.as_map
          raise Error.parse("prayspec", "skill must be a map") unless entry

          PackageSkill.new(
            path: map_string(entry, "path") || raise(Error.parse("prayspec", "skill missing path")),
            summary: map_string(entry, "summary")
          )
        end
      end

      def parse_templates(value)
        map = Literal.parse_literal_map(value)
        map.transform_values do |literal|
          entry = literal.as_map
          raise Error.parse("prayspec", "template must be a map") unless entry

          PackageTemplate.new(
            path: map_string(entry, "path") || raise(Error.parse("prayspec", "template missing path")),
            summary: map_string(entry, "summary")
          )
        end
      end

      def parse_string_map(value)
        Literal.parse_literal_map(value).transform_values { |literal| string_from_value(literal) }
      end

      def map_string(map, key)
        map[key]&.as_string
      end

      def map_string_array(map, key)
        values = map[key]&.as_array
        return [] unless values

        values.filter_map(&:as_string)
      end

      def array_of_strings(value)
        array = Literal.parse_literal(value)
        values = array.as_array
        raise Error.parse("prayspec", "expected array") unless values

        values.map { |entry| string_from_value(entry) }
      end

      def string_from_value(value)
        text = value.as_string
        raise Error.parse("prayspec", "expected string-like literal, found #{value.inspect}") unless text

        text
      end

      def string_from_literal(value)
        string_from_value(Literal.parse_literal(value))
      end
    end

    def parse_package_spec(text)
      lines = Literal.prepare_parser_lines(text)
      BlockParser.new(lines).parse_root
    end

    class BlockParser
      include ParserHelpers

      def initialize(lines)
        @lines = lines
        @cursor = 0
      end

      def parse_root
        expect_start!
        spec = PackageSpec.new
        while (statement = next_statement)
          if statement == "end"
            package = spec.canonicalized
            package.validate_relative_paths!
            Inputs.validate(package)
            return package
          end

          apply_statement(spec, statement)
        end
        raise Error.parse("prayspec", "missing 'end'")
      end

      def expect_start!
        statement = next_statement
        raise Error.parse("prayspec", "empty package spec") unless statement
        unless statement.start_with?("Package::Specification.new")
          raise Error.parse("prayspec", "expected Package::Specification.new")
        end
      end

      def apply_statement(spec, statement)
        case statement
        when /\Aspec\.add_dependency (.+)\z/
          spec.dependencies << parse_dependency(Regexp.last_match(1), false)
        when /\Aspec\.add_optional_dependency (.+)\z/
          spec.dependencies << parse_dependency(Regexp.last_match(1), true)
        when /\Aspec\.upstream (.+)\z/
          raise Error.parse("prayspec", "upstream may only be declared once") if spec.upstream || spec.git_upstream

          rest = Regexp.last_match(1)
          parts = Literal.split_top_level(rest, ",")
          if parts.any? { |part| Literal.find_top_level(part, ":") }
            spec.git_upstream = GitUpstreamDeclaration.parse(parts)
          else
            spec.upstream = parse_upstream(rest)
          end
        when /\Aspec\.(.+) = (.+)\z/
          apply_assignment(spec, Regexp.last_match(1).strip, Regexp.last_match(2).strip)
        else
          raise Error.parse("prayspec", "unrecognized statement: #{statement}")
        end
      end

      STRING_ASSIGNMENTS = {
        "name" => :name=,
        "version" => :version=,
        "summary" => :summary=,
        "description" => :description=,
        "license" => :license=,
        "homepage" => :homepage=,
        "source_code_uri" => :source_code_uri=,
        "changelog_uri" => :changelog_uri=,
        "prayfile_version" => :prayfile_version=,
        "pray_version" => :prayfile_version=
      }.freeze

      def apply_assignment(spec, field, value)
        setter = STRING_ASSIGNMENTS[field]
        if setter
          spec.public_send(setter, string_from_literal(value))
          return
        end

        case field
        when "authors" then spec.authors = array_of_strings(value)
        when "maintainers" then spec.maintainers = array_of_strings(value)
        when "files" then spec.files = array_of_strings(value)
        when "targets" then spec.targets = array_of_strings(value)
        when "related" then spec.related = array_of_strings(value)
        when "types", "inputs"
          raise Error.parse("prayspec", "duplicate #{field}") if spec[field]
          spec[field] = Literal.parse_literal_map(value).transform_values { |v| Inputs.data(v) }
        when "exports" then spec.exports = parse_exports(value)
        when "skills" then spec.skills = parse_skills(value)
        when "templates" then spec.templates = parse_templates(value)
        when "adapters" then spec.adapters = parse_string_map(value)
        when "metadata" then spec.metadata = Literal.parse_literal_map(value)
        else
          raise Error.parse("prayspec", "unsupported assignment: #{field}")
        end
      end

      def next_statement
        while @cursor < @lines.length
          statement = @lines[@cursor].strip
          @cursor += 1
          next if statement.empty?

          while !statement.end_with?(" do") && statement != "end" && @cursor < @lines.length &&
              (statement.rstrip.end_with?(",") || !Literal.is_balanced?(statement))
            next_line = @lines[@cursor].strip
            @cursor += 1
            next if next_line.empty?

            statement = "#{statement} #{next_line}"
          end
          return statement
        end
        nil
      end
    end
  end

  extend PackageSpecParser
end
