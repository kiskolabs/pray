# frozen_string_literal: true

module Pray
  module Render
    module_function

    def render_project(project)
      InputRender.check_extras(project)
      planned_provisioned_files(project).each { |file| expected_file(project, file) }
      project.manifest.targets.flat_map do |target|
        target.outputs.map do |output|
          rendered = render_target(project, target, output)
          if target.max_bytes && rendered.content.bytesize > target.max_bytes
            raise Error.render(
              "target `#{target.name}` output `#{output}` is #{rendered.content.bytesize} bytes; " \
              "max_bytes is #{target.max_bytes}"
            )
          end
          ids = rendered.managed_spans.map(&:id)
          if ids.uniq.size != ids.size || rendered.content.scan(/^[ \t]*<!-- pray:[a-z0-9]+ -->[ \t]*\r?$/).size != ids.size * 2
            raise Error.render(Verify.marker_error(output).message)
          end
          rendered
        end
      end
    end
  end
end
