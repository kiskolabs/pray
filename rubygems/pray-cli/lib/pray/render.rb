# frozen_string_literal: true

require "fileutils"
require "pathname"
require_relative "render_content"
require_relative "render_managed"
require_relative "render_project"
require_relative "render_provisioned"

module Pray
  RenderedTarget = Struct.new(:path, :content, :managed_spans) do
    def initialize(path:, content:, managed_spans: [])
      super
    end
  end

  module Render
    module_function

    def write_rendered_targets(project, rendered, previous_lockfile = nil)
      Transaction.run(project.project_root) { RenderDest.write_rendered_targets(project, rendered, previous_lockfile) }
    end

    def materialize_provisioned_exports(project, previous_lockfile = nil) = RenderDest.materialize(project, previous_lockfile)

    def render_target(project, target, output)
      ComposeDest.ensure_html_comment_dest!(output)
      if target.scoped && target.mode == "compose"
        return render_scoped_compose(project, target, output)
      end
      render_legacy_compose(project, target, output)
    end

    def render_scoped_compose(project, target, output)
      builder = ContentBuilder.new
      append_header(builder, project, target, output)
      symbols = project.manifest.symbols || {}
      managed_spans = []
      locals_by_path = project.local_files.to_h { |local| [local.manifest_path, local] }
      packages_by_name = project.packages.to_h { |package| [package.declaration.name, package] }

      (target.entries || []).each do |entry|
        if entry.kind == "local"
          local = locals_by_path[entry.path]
          append_managed_local(builder, managed_spans, local, target, output, symbols) if local
        else
          package = packages_by_name[entry.name]
          next unless package
          next unless Environment.package_matches_environment?(package.declaration.groups, project.environment)

          package.selected_exports.each do |export|
            next unless should_inline_export?(package, export)

            append_managed_export(builder, managed_spans, package, export, target, output, symbols)
          end
        end
      end

      RenderedTarget.new(path: output, content: builder.finish, managed_spans: managed_spans)
    end

    def render_legacy_compose(project, target, output)
      builder = ContentBuilder.new
      append_header(builder, project, target, output)

      unbound_locals = project.local_files.select do |local|
        declaration = project.manifest.local.find { |entry| entry.path == local.manifest_path }
        declaration.nil? || !declaration.bound
      end

      unless unbound_locals.empty?
        builder.append_line("## Additional instructions")
        builder.append_empty_line
      end
      symbols = project.manifest.symbols || {}
      managed_spans = []
      unbound_locals.each do |local|
        next if local.content.empty? && local.optional

        builder.append_line("### #{local.manifest_path}")
        append_managed_local(builder, managed_spans, local, target, output, symbols)
      end

      builder.append_line("## Shared instructions")
      builder.append_empty_line

      project.packages.each do |package|
        next unless Environment.package_matches_environment?(package.declaration.groups, project.environment)
        next unless Destination.package_bound_to_compose?(package.declaration, target)

        package.selected_exports.each do |export|
          next unless should_inline_export?(package, export)

          append_managed_export(builder, managed_spans, package, export, target, output, symbols)
        end
      end

      RenderedTarget.new(path: output, content: builder.finish, managed_spans: managed_spans)
    end

    def append_header(builder, project, target, output)
      text = ComposeDest.header_text(target, output, project.manifest.render.header)
      return unless text

      builder.append_body(text)
      builder.append_empty_line
    end

    def should_inline_export?(package, export_name)
      export = package.spec.exports[export_name]
      export.nil? || %w[fragment file].include?(export.kind)
    end
  end
end
