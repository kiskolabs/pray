# frozen_string_literal: true

module Pray
  module Render
    module_function

    def layout_rendered_targets(project, rendered, previous_lockfile = project.previous_lockfile)
      rendered.map do |target|
        PathSafety.validate_destination_path!(target.path)
        RenderDest.ensure_safe_destination_ancestors!(project.project_root, target.path, target.path)
        path = File.join(project.project_root, target.path)
        retired = RenderReconcile.retired_span_checksums(previous_lockfile, target)
        content = RenderDest.layout_rendered_content(path, target.path, target.content, retired, previous_lockfile)
        RenderedTarget.new(
          path: target.path,
          content: content,
          managed_spans: RenderPatch.relocate_managed_spans(content, target.managed_spans)
        )
      end
    end
  end
end
