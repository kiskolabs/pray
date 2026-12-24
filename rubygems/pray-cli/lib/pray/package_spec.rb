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
    :source_code_uri, :changelog_uri, :prayfile_version,
    :upstream_uri, :upstream_license, :copyright, :modified, :notice, :files, :exports,
    :skills, :templates, :adapters, :targets, :related, :dependencies, :metadata, :upstream, :git_upstream, :types, :inputs
  ) do
    def initialize(
      name: "", version: "", summary: nil, description: nil, authors: [], maintainers: [], license: nil,
      homepage: nil, source_code_uri: nil, changelog_uri: nil, prayfile_version: nil,
      upstream_uri: nil, upstream_license: nil, copyright: nil, modified: nil, notice: nil,
      files: [], exports: {}, skills: {}, templates: {}, adapters: {}, targets: [],
      related: [], dependencies: [], metadata: {}, upstream: nil, git_upstream: nil, types: nil, inputs: nil
    )
      super
    end

    def deprecation_warnings
      keywords = []
      keywords << "spec.skills" unless skills.nil? || skills.empty?
      keywords << "skill" if (exports || {}).values.any? { |export| export.kind == "skill" }
      return keywords if keywords.empty?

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
            kind: entry["type"]&.as_string || "fragment",
            path: entry["path"]&.as_string || raise(Error.parse("prayspec", "export #{name} missing path")),
            summary: entry["summary"]&.as_string,
            only: keyword_array(entry, "only"),
            except: keyword_array(entry, "except"),
            default_path: entry["default_path"]&.as_string
          )
        end
        exports
      end

      def named_paths(value, label, type)
        Literal.parse_literal_map(value).transform_values do |literal|
          entry = literal.as_map
          raise Error.parse("prayspec", "#{label} must be a map") unless entry

          path = entry["path"]&.as_string
          raise Error.parse("prayspec", "#{label} missing path") unless path

          type.new(path: path, summary: entry["summary"]&.as_string)
        end
      end

      def parse_string_map(value)
        Literal.parse_literal_map(value).transform_values { |literal| string_from_value(literal) }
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
        while (statement = next_raw_statement)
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
        statement = next_raw_statement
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
        when /\Aspec\.([^=]+) = (.+)\z/
          apply_assignment(spec, Regexp.last_match(1).strip, Regexp.last_match(2).strip)
        else
          raise Error.parse("prayspec", "unrecognized statement: #{statement}")
        end
      end

      def apply_assignment(spec, field, value)
        case field
        when "name", "version", "summary", "description", "license", "homepage",
             "source_code_uri", "changelog_uri", "prayfile_version",
             "upstream_uri", "upstream_license", "copyright", "modified", "notice"
          spec[field] = string_from_literal(value)
        when "pray_version"
          spec.prayfile_version = string_from_literal(value)
        when "authors", "maintainers", "files", "targets", "related"
          spec[field] = array_of_strings(value)
        when "types", "inputs"
          raise Error.parse("prayspec", "duplicate #{field}") if spec[field]
          spec[field] = Literal.parse_literal_map(value).transform_values { |v| Inputs.data(v) }
        when "exports" then spec.exports = parse_exports(value)
        when "skills" then spec.skills = named_paths(value, "skill", PackageSkill)
        when "templates" then spec.templates = named_paths(value, "template", PackageTemplate)
        when "adapters" then spec.adapters = parse_string_map(value)
        when "metadata" then spec.metadata = Literal.parse_literal_map(value)
        else
          raise Error.parse("prayspec", "unsupported assignment: #{field}")
        end
      end

      include Literal::Statements
    end
  end

  extend PackageSpecParser
end
