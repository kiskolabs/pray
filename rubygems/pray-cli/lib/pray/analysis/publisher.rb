# frozen_string_literal: true

require_relative "corpus"

module Pray
  module Analysis
    module_function

    def publisher(root, name, options, cases, budget)
      spec = Pray.parse_package_spec(read(root, name, MAX_BYTES))
      spec.validate_relative_paths!
      limit! if spec.files.size > 512 || spec.exports.size > 512
      base = File.dirname(File.join(root, normalize(name)))
      remaining = MAX_BYTES
      files = spec.files.sort.to_h do |file|
        text = read(base, file, remaining)
        remaining -= text.bytesize
        [file, text]
      end
      InputRender.scan(spec, files)
      reports = (cases.empty? ? [nil] : cases).map do |item|
        run_case(spec, files, options, item, budget)
      end
      {"scope" => "prayspec", "package" => spec.name, "reports" => reports}
    end

    def run_case(spec, files, options, item, budget)
      report = Report.new(item ? item.fetch("name") : "source", options, budget)
      exports = (item&.fetch("exports", nil) || spec.exports.keys).sort
      binds = item&.fetch("binds", {}) || {}
      invalid! if spec.inputs && !(binds.keys - spec.inputs.keys).empty?
      manifest = Pray.parse_manifest('prayfile "1"')
      manifest.symbols = binds
      exports.each do |name|
        export = spec.exports.fetch(name) { invalid! }
        selected_files(export, files).each do |path, text|
          if item && text.valid_encoding?
            text = filled(text, manifest, spec, name, path, budget.remaining)
          end
          report.add(path, text, export: name)
        end
      end
      report.output
    end

    def selected_files(export, files)
      unless %w[folder skill].include?(export.kind)
        return [[export.path, files.fetch(export.path) { raise Error.integrity("missing export #{export.path}") }]]
      end

      prefix = "#{export.path.delete_suffix("/")}/"
      files.select do |file, _|
        next false unless file.start_with?(prefix)

        path = file.delete_prefix(prefix)
        (export.only.empty? || export.only.include?(path)) && !export.except.include?(path)
      end
    end

    def filled(text, manifest, spec, name, path, remaining)
      values = {}
      Substitute.expand(text) do |key|
        value = values[key] ||= InputRender.substitute("((pray:#{key}))", manifest, spec, name, path)
        remaining -= value.bytesize
        limit! if remaining.negative?
        value
      end
    end
  end
end
