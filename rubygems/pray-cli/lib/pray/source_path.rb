# frozen_string_literal: true

require "pathname"

module Pray
  module SourcePath
    SAFE_OPEN = (File.const_defined?(:NOFOLLOW) ? File::NOFOLLOW : 0) |
      (File.const_defined?(:NONBLOCK) ? File::NONBLOCK : 0)

    module_function

    def declared_directory(root, relative, label)
      reject_symlinks!(root, relative, label)
      File.expand_path(relative, root)
    end

    def reject_symlinks!(root, relative, label)
      path = Pathname(relative)
      current = path.absolute? ? File::SEPARATOR : root
      status = nil
      path.each_filename do |component|
        current = File.join(current, component)
        status = File.lstat(current)
        raise Error.integrity("#{label} uses a symbolic link: #{relative}") if status.symlink?
      rescue Errno::ENOENT
        return nil
      end
      status
    end

    def read(root, relative, label)
      status = reject_symlinks!(root, relative, label)
      raise Error.integrity("#{label} missing: #{relative}") unless status
      raise Error.integrity("#{label} is a directory: #{relative}") if status.directory?

      read_regular(File.join(root, relative), label)
    end

    def read_regular(path, label, limit = nil)
      File.open(path, File::RDONLY | SAFE_OPEN) do |file|
        raise Error.integrity("#{label} is not a regular file") unless file.stat.file?

        file.binmode.read(limit) || "".b
      end
    end
  end
end
