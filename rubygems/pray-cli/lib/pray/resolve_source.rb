# frozen_string_literal: true

module Pray
  module ResolveSource
    module_function

    def package_source(project, declaration)
      return if declaration.path || declaration.tarball

      sources = project.manifest.sources.to_h { |source| [source.name, source] }
      sources[implied_source_name(declaration, sources)]
    end

    def implied_source_name(declaration, sources)
      return declaration.source if declaration.source

      namespace = package_namespace(declaration.name)
      return namespace if namespace && sources.key?(namespace)

      unless declaration.name.include?("/")
        path_sources = sources.select { |_name, source| source.kind == "path" }
        return path_sources.keys.first if path_sources.length == 1
      end

      case sources.length
      when 0 then nil
      when 1 then sources.keys.first
      else
        raise Error.resolution(
          "package #{declaration.name} requires source: when multiple sources are declared " \
          "and the package namespace does not match a source"
        )
      end
    end

    def package_namespace(name)
      name.include?("/") ? name.split("/", 2).first : nil
    end
  end
end
