# frozen_string_literal: true

require "pathname"

module Pray
  module LockfileIO
    module_function

    def project_prefix(project_root)
      File.join(File.absolute_path(project_root), "") if File.absolute_path?(project_root)
    end

    def relative_lockfile_path(project_root, path, prefix = project_prefix(project_root))
      if prefix
        absolute = File.absolute_path(path, prefix)
        if absolute.start_with?(prefix) && absolute != prefix && !absolute.start_with?("//")
          return format_relative_lockfile_path(absolute.delete_prefix(prefix))
        end
      end

      root = Pathname(project_root)
      absolute = root.join(path)
      format_relative_lockfile_path(absolute.relative_path_from(root))
    rescue ArgumentError
      format_relative_lockfile_path(Pathname(path).cleanpath)
    end

    def format_relative_lockfile_path(relative)
      text = relative.to_s.tr("\\", "/")
      (text == "." || text.start_with?("./")) ? text : "./#{text}"
    end

    def normalize_lockfile_artifact(project_root, artifact, package_root, relative = nil)
      return artifact unless artifact.start_with?("path:")

      path_text = artifact.delete_prefix("path:")
      if path_text != package_root && Pathname(path_text).absolute?
        relative = relative_lockfile_path(project_root, path_text)
      end
      relative ||= relative_lockfile_path(project_root, package_root)
      "path:#{relative}"
    end
  end
end
