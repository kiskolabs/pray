# frozen_string_literal: true

module Pray
  module InputRender
    module_function

    def scan(spec, files)
      return unless spec.inputs || spec.types

      spec.exports.each do |name, export|
        found = {}
        sources(export, files).each do |bytes|
          text = bytes.dup.force_encoding(Encoding::UTF_8)
          next unless text.valid_encoding?

          Substitute.expand(text) do |key|
            found[key] = true
            ""
          end
        end
        diff = (found.keys - export.inputs) + (export.inputs - found.keys)
        raise Error.render("input list differs from body at #{diff.first}") unless diff.empty?
      rescue Error => error
        raise Error.render("#{spec.name} export #{name} #{export.path}: #{error.message}")
      end
    end

    def sources(export, files)
      unless %w[folder skill].include?(export.kind)
        return [files.fetch(export.path) { raise Error.integrity("missing export #{export.path}") }]
      end

      prefix = "#{export.path.delete_suffix("/")}/"
      files.filter_map do |path, bytes|
        next unless path.start_with?(prefix)

        relative = path.delete_prefix(prefix)
        next unless export.only.empty? || export.only.include?(relative)
        bytes unless export.except.include?(relative)
      end
    end

    def winner(manifest, spec, export, key)
      exports = manifest.export_binds.dig(spec.name, export)
      return ["export", exports[key]] if exports&.key?(key)
      prayer = manifest.prayer_binds[spec.name]
      return ["prayer", prayer[key]] if prayer&.key?(key)
      return ["project", manifest.symbols[key]] if manifest.symbols.key?(key)
      input = spec.inputs[key]
      ["default", input["default"]] if input.key?("default")
    end

    def substitute(text, manifest, spec, export, output)
      rendered = {}
      Substitute.expand(text) do |key|
        next rendered[key] if rendered.key?(key)

        rendered[key] = if spec&.inputs || spec&.types
          typed(manifest, spec, export, key)
        else
          raise Error.render("input #{key} requires spec.inputs") if manifest.symbols_policy == "strict"

          value = manifest.local_binds.dig(output, export, key) unless spec
          value ||= manifest.symbols[key]
          raise Error.render("unknown pray symbol `#{key}` or expected String") unless value.is_a?(String)

          value
        end
      end
    rescue Error => error
      raise Error.render("#{spec&.name || "local"} export #{export} dest #{output}: #{error.message}")
    end

    def local_plan(project, rendered)
      lines = []
      rendered.flat_map(&:managed_spans).select(&:local_embed?).each do |span|
        local = project.local_files.find { |item| item.manifest_path == span.export }
        Substitute.expand(local.content) do |key|
          scope = project.manifest.local_binds.dig(span.target, span.export)&.key?(key) ? "local" : "project"
          lines << "input #{span.export} #{span.target} #{key} (#{scope})"
          ""
        end
      end
      lines
    end

    def plan(project, rendered)
      lines = local_plan(project, rendered)
      packages = project.packages.to_h { |package| [package.spec.name, package] }
      report = lambda do |name, export, body|
        spec = packages.fetch(name).spec
        Substitute.expand(body) do |key|
          scope = spec.inputs && winner(project.manifest, spec, export, key)&.first
          lines << "input #{name} #{export} #{key} (#{scope || "project"})"
          ""
        end
      end
      rendered.flat_map(&:managed_spans).reject(&:local_embed?).each do |span|
        body = packages.fetch(span.package).export_bodies.fetch(span.export)
        report.call(span.package, span.export, body)
      end
      Render.planned_provisioned_files(project).each do |file|
        text = (file.bytes || File.binread(file.source)).dup.force_encoding(Encoding::UTF_8)
        report.call(file.package, file.export, text) if text.valid_encoding?
      end
      lines.uniq.sort
    end

    def check_extras(project)
      manifest = project.manifest
      extra = lambda do |owner, key|
        message = "unknown input #{key} for #{owner}"
        raise Error.render(message) if manifest.symbols_policy == "strict"

        warn "warning: #{message}"
      end
      project.packages.each do |package|
        spec = package.spec
        manifest.prayer_binds[spec.name]&.each_key do |key|
          extra.call(spec.name, key) unless spec.inputs&.key?(key)
        end
        manifest.export_binds[spec.name]&.each do |name, values|
          values.each_key { |key| extra.call("#{spec.name} #{name}", key) unless spec.exports[name]&.inputs&.include?(key) }
        end
      end
      check_shared(project, manifest, extra)
    end

    def check_shared(project, manifest, extra)
      manifest.symbols.each_key do |key|
        next if project.packages.any? { |p| p.spec.inputs&.key?(key) || p.export_bodies.values.any? { |s| s.include?("((pray:#{key}))") } }
        next if project.local_files.any? { |local| local.content.include?("((pray:#{key}))") }

        extra.call("project", key)
      end
      manifest.local_binds.each_value do |paths|
        paths.each do |path, binds|
          binds.each_key do |key|
            extra.call(path, key) unless project.local_files.any? { |l| l.manifest_path == path && l.content.include?("((pray:#{key}))") }
          end
        end
      end
    end

    def typed(manifest, spec, export, key)
      unless spec.exports[export]&.inputs&.include?(key)
        raise Error.render("undeclared input #{key}")
      end
      type = spec.inputs[key].fetch("type", "String")
      resolved = winner(manifest, spec, export, key)
      raise Error.render("missing input #{key}, expected #{type}") unless resolved

      Inputs.render(spec.types || {}, type, resolved.last) || raise(Error.render("input #{key} expected #{type}"))
    end
  end
end
