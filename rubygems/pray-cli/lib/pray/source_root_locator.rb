# frozen_string_literal: true

require "json"
require "open3"
require "pathname"

module Pray
  module SourceRootLocator
    DEFAULT_HOST_PRAYERS_SUBDIR = "prayers"
    HOST_SOURCE_KINDS = %w[gem npm crate hex pypi].freeze

    HostPackageLocation = Struct.new(:install_root, :version, keyword_init: true)

    module_function

    def host_source_kind?(kind)
      HOST_SOURCE_KINDS.include?(kind)
    end

    def host_manager_keywords
      HOST_SOURCE_KINDS
    end

    def validate_host_package_name!(kind, name)
      pattern = if kind == "npm" && name.start_with?("@")
        /\A@[a-z0-9_][\w.-]*\/[a-z0-9_][\w.-]*\z/i
      else
        /\A[a-z0-9_][\w.-]*\z/i
      end
      return if pattern.match?(name) && !name.include?("./") && !name.end_with?(".")

      raise Error.parse("manifest", "#{kind}: invalid package name")
    end

    def host_relative_path?(path)
      !path.strip.empty? && !path.start_with?("/") && !path.match?(/[\\:"<>|?*]/) &&
        path.bytes.none? { |byte| byte < 32 } && path.split("/").none? { |part| part != "." && part.end_with?(".", " ") }
    end

    def validate_host_subdir!(subdir)
      return if host_relative_path?(subdir)

      raise Error.parse("manifest", "subdir must be a portable relative path")
    end

    def locate_host_package(project_root, kind, package_name, options, cargo_packages)
      validate_host_package_name!(kind, package_name)
      key = [kind, package_name]
      override = options.host_packages[key]
      return override if override

      case kind
      when "gem" then probe_gem(project_root, package_name)
      when "npm" then probe_npm(project_root, package_name)
      when "crate" then cargo_packages.locate(project_root, package_name)
      when "hex" then probe_hex(project_root, package_name)
      when "pypi" then probe_pypi(project_root, package_name)
      else
        raise Error.unsupported("source kind #{kind} is not a host package locator")
      end
    end

    def host_prayers_directory(location, kind, package_name, subdir)
      relative = subdir || DEFAULT_HOST_PRAYERS_SUBDIR
      validate_host_subdir!(relative)
      label = "#{kind} package #{package_name} prayers directory"
      directory = SourcePath.declared_directory(location.install_root, relative, label)
      raise Error.resolution("#{label} was not found: #{relative}") unless File.directory?(directory)

      directory
    end

    def probe_gem(project_root, package_name)
      gemfile = project_gemfile(project_root)
      raise missing_host_package("gem", package_name) unless gemfile

      env = defined?(Bundler) ? Bundler.unbundled_env : ENV.to_h
      env["BUNDLE_FROZEN"] = "true"
      env["BUNDLE_GEMFILE"] = gemfile.to_s
      stdout = probe_metadata(
        "gem", package_name, project_root, "bundle", "info", package_name,
        env: env, unsetenv_others: true
      )
      install_root = stdout.lines.reverse_each.find { |line| line.start_with?("\tPath: ") }&.delete_prefix("\tPath: ")&.chomp
      unless install_root && Pathname.new(install_root).absolute? && File.directory?(install_root)
        raise missing_host_package("gem", package_name)
      end

      heading = "* #{package_name} ("
      version = stdout.each_line.map(&:strip).find { |line| line.start_with?(heading) && line.end_with?(")") }
      HostPackageLocation.new(install_root: install_root, version: version&.delete_prefix(heading)&.delete_suffix(")")&.split&.first)
    end

    def project_gemfile(project_root)
      Pathname.new(project_root).ascend.lazy.flat_map { |directory|
        [directory.join("Gemfile"), directory.join("gems.rb")]
      }.find(&:file?)
    end

    def probe_npm(project_root, package_name)
      candidate = File.join(project_root, "node_modules", package_name)
      raise missing_host_package("npm", package_name) unless File.directory?(candidate)

      version = begin
        metadata = JSON.parse(File.read(File.join(candidate, "package.json")))
        metadata["version"] if metadata.is_a?(Hash) && metadata["version"].is_a?(String)
      rescue SystemCallError, JSON::ParserError
        nil
      end
      HostPackageLocation.new(install_root: candidate, version: version)
    end

    def probe_hex(project_root, package_name)
      candidate = File.join(project_root, "deps", package_name)
      raise missing_host_package("hex", package_name) unless File.directory?(candidate)

      HostPackageLocation.new(install_root: candidate, version: nil)
    end

    def probe_pypi(project_root, package_name)
      stdout = probe_metadata("pypi", package_name, project_root, "pip", "show", package_name)
      location = metadata_field(stdout, "Location:")
      raise missing_host_package("pypi", package_name) unless location && Pathname.new(location).absolute?

      module_name = package_name.downcase.split(/[-_.]+/).reject(&:empty?).join("_")
      install_root = File.join(location, module_name)
      raise missing_host_package("pypi", package_name) unless File.directory?(install_root)

      HostPackageLocation.new(install_root: install_root, version: metadata_field(stdout, "Version:"))
    end

    def metadata_field(text, label)
      text.each_line.map(&:lstrip).find { |line| line.start_with?(label) }&.delete_prefix(label)&.strip
    end

    def probe_metadata(kind, name, project_root, *command, env: {}, unsetenv_others: false)
      stdout, _stderr, status = Open3.capture3(env, *command, chdir: project_root, unsetenv_others: unsetenv_others)
      raise missing_host_package(kind, name) unless status.success?

      stdout
    rescue Errno::ENOENT
      raise missing_host_package(kind, name)
    end

    def missing_host_package(kind, package_name)
      Error.resolution("#{kind} package #{package_name} was not found in the project install tree")
    end
  end
end

require_relative "source_root_locator/cargo_packages"
