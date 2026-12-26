# frozen_string_literal: true

module Pray
  module ManifestMethods
    module ParserBlocks
      def read_binds(values, exports = nil)
        while (statement = next_statement)
          return if statement == "end"

          if (match = statement.match(/\Aexport (.+) do\z/))
            raise Error.parse("manifest", "export requires a prayer") unless exports
            read_binds(exports[string_from_literal(match[1])] ||= {})
            next
          end
          assignment = StatementSurface.split_symbol_assignment(statement)
          unless assignment
            raise Error.parse(
              "manifest",
              "unsupported statement inside pray/template block: #{statement}"
            )
          end

          key, value_literal = assignment
          unless Substitute.pray_symbol_key?(key)
            raise Error.parse("manifest", "invalid pray symbol key `#{key}`")
          end
          if values.key?(key)
            raise Error.parse("manifest", "duplicate pray symbol `#{key}`")
          end

          value = Inputs.data(Literal.parse_literal(value_literal))
          raise Error.parse("manifest", "invalid bind for #{key}") unless Inputs.argument?(value)
          values[key] = value
        end
        raise Error.parse("manifest", "missing 'end' for pray/template block")
      end

      def read_prayer_binds(manifest, name)
        values = {}
        exports = {}
        read_binds(values, exports)
        merge_binds(manifest.prayer_binds[name] ||= {}, values) unless values.empty?
        exports.each do |key, binds|
          maps = manifest.export_binds[name] ||= {}
          merge_binds(maps[key] ||= {}, binds)
        end
      end

      def merge_binds(existing, values)
        existing.merge!(values) do |key, old, value|
          raise Error.parse("manifest", "conflicting bind #{key}") unless old == value
          value
        end
      end

      def parse_group_block(manifest)
        while (statement = next_statement)
          return if statement == "end"
          if (match = statement.match(/\Aagent (.+)\z/))
            manifest.note_deprecated_keyword("agent")
            apply_pray_statement(manifest, match[1], nil)
          elsif (match = statement.match(/\A(?:package|pray|use|include) (.+)\z/))
            apply_pray_statement(manifest, match[1], nil)
          elsif /\Agroup (.+)\z/.match?(statement)
            raise Error.parse("manifest", "nested group blocks are not supported")
          else
            raise Error.parse(
              "manifest",
              "group blocks only support agent, package, or pray declarations: #{statement}"
            )
          end
        end
        raise Error.parse("manifest", "missing 'end' for group block")
      end

      def parse_destination_block(manifest, rest, mode)
        unless rest.rstrip.end_with?("do")
          label = (mode == "compose") ? "compose" : "tree"
          raise Error.parse("manifest", "#{label} must use a block")
        end

        header = rest.sub(/\s*do\z/, "").strip
        values, keywords = parse_call(header)
        raise Error.parse("manifest", "destination missing path") if values.empty?

        path = string_from_value(values.first)
        target = Destination.new_destination_target(mode, path)
        target.header = destination_header_keyword(mode, keywords)
        manifest.targets << target
        index = manifest.targets.length - 1
        parse_destination_body(manifest, index, mode)
      end

      def parse_destination_body(manifest, index, mode)
        while (statement = next_statement)
          return if statement == "end"

          apply_destination_statement(manifest, statement, index, mode)
        end
        raise Error.parse("manifest", "missing 'end' for destination block")
      end

      def apply_destination_statement(manifest, statement, index, mode)
        if (match = statement.match(/\Aagent (.+)\z/))
          manifest.note_deprecated_keyword("agent")
          apply_pray_statement(manifest, match[1], index)
          return
        end
        if (match = statement.match(/\A(?:pray|use|include|package) (.+)\z/))
          apply_pray_statement(manifest, match[1], index)
          return
        end
        if mode == "compose" && (match = statement.match(/\Alocal (.+)\z/))
          bind_compose_local(manifest, index, match[1])
          return
        end
        raise Error.parse("manifest", "unsupported statement inside destination block: #{statement}")
      end

      def bind_compose_local(manifest, index, rest)
        local = parse_local_decl(rest)
        local.bound = true
        bind_local_entry(manifest.targets[index], local.path)
        upsert_local(manifest, local)
      end

      def parse_file_block(manifest, rest)
        unless rest.rstrip.end_with?("do")
          raise Error.parse("manifest", "file must use a block (or use pray ..., file: \"path\")")
        end

        header = rest.sub(/\s*do\z/, "").strip
        values, = parse_call(header)
        raise Error.parse("manifest", "file block missing path") if values.empty?

        parse_file_body(manifest, string_from_value(values.first))
      end

      def parse_file_body(manifest, file_path)
        saw_package = false
        while (statement = next_statement)
          if statement == "end"
            unless saw_package
              raise Error.parse("manifest", "file block requires a pray package")
            end
            return
          end
          saw_package = true if apply_file_body_statement(manifest, statement, file_path)
        end
        raise Error.parse("manifest", "missing 'end' for file block")
      end

      def apply_file_body_statement(manifest, statement, file_path)
        if (match = statement.match(/\Aagent (.+)\z/))
          manifest.note_deprecated_keyword("agent")
          rest = match[1]
          package = package_with_groups(*parse_call(rest.delete_suffix(" do")))
          bind_file_package(manifest, package, file_path, rest.end_with?(" do"))
          return true
        end
        if (match = statement.match(/\A(?:pray|use|include|package) (.+)\z/))
          rest = match[1]
          values, keywords = parse_call(rest.delete_suffix(" do"))
          if values.length == 1 && keywords.empty?
            first = string_from_value(values.first)
            if Destination.local_path_form?(first)
              raise Error.parse("manifest", "file: requires a package")
            end
          end
          bind_file_package(manifest, package_with_groups(values, keywords), file_path, rest.end_with?(" do"))
          return true
        end
        raise Error.parse("manifest", "unsupported statement inside file block: #{statement}")
      end

      def bind_file_package(manifest, package, file_path, block)
        read_prayer_binds(manifest, package.name) if block
        if package.file
          raise Error.parse("manifest", "file: keyword is invalid inside a file block")
        end
        package.file = file_path
        package.bound = true
        package.roles << "file" unless package.roles.include?("file")
        upsert_package(manifest, package)
      end

      def apply_pray_statement(manifest, rest, destination_index)
        block = rest.end_with?(" do")
        rest = rest.delete_suffix(" do")
        values, keywords = parse_call(rest)
        raise Error.parse("manifest", "pray missing package or path") if values.empty?

        first = string_from_value(values.first)
        if apply_local_pray_path(manifest, first, keywords, values, destination_index)
          return unless block
          output = destination_index && manifest.targets[destination_index].outputs.first
          raise Error.parse("manifest", "local binds require compose") unless output
          paths = manifest.local_binds[output] ||= {}
          values = paths[first] ||= {}
          read_binds(values)
          raise Error.parse("manifest", "expected local string") unless values.values.all?(String)
          return
        end
        read_prayer_binds(manifest, first) if block

        package = package_with_groups(values, keywords)
        bind_pray_package(manifest, package, destination_index)
      end

      def apply_local_pray_path(manifest, first, keywords, values, destination_index)
        file_dest = keywords["file"]&.as_string
        other_package_signal = values.length > 1 ||
          %w[source export exports optional path git tag rev tarball oci targets features only except]
            .any? { |key| keywords.key?(key) }
        Destination.try_apply_local_pray(manifest, first, file_dest, other_package_signal, destination_index)
      end

      def package_signal?(values, keywords)
        return true if values.length > 1

        %w[source export exports file optional path git tag rev tarball oci targets features only except]
          .any? { |key| keywords.key?(key) }
      end

      def bind_pray_package(manifest, package, destination_index)
        if package.file
          if destination_index
            raise Error.parse("manifest", "file: is mutually exclusive with compose/tree nesting")
          end
          package.bound = true
          package.roles << "file" unless package.roles.include?("file")
        end
        if destination_index
          mode = manifest.targets[destination_index].mode
          package.bound = true
          role = Destination.role_for_destination(mode)
          package.roles << role if role && !package.roles.include?(role)
          bind_package_entry(manifest.targets[destination_index], package.name)
        end
        upsert_package(manifest, package)
      end

      def parse_target_block(manifest, target_index)
        while (statement = next_statement)
          return if statement == "end"

          target = manifest.targets[target_index]
          raise Error.manifest("target index out of range") unless target

          manifest.note_deprecated_keyword("output") if statement.start_with?("output ")
          manifest.note_deprecated_keyword("skills") if statement.start_with?("skills ")
          apply_target_statement(target, statement)
        end
        raise Error.parse("manifest", "missing 'end' for target block")
      end
    end
  end
end
