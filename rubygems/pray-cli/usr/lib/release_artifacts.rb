# frozen_string_literal: true

require "digest"
require "fileutils"
require "rubygems/package"
require "open3"
require "stringio"

module ReleaseArtifacts
  # RubyGems retains ownership of tar entries, signatures and checksums.
  class ReleaseGem < Gem::Package
    def gzip_to(io)
      input = StringIO.new(+"".b)
      yield input
      bytes, error, status = Open3.capture3("libdeflate-gzip", "-12", "-c", stdin_data: input.string, binmode: true)
      abort "libdeflate-gzip failed: #{error}" unless status.success?

      io.write(bytes)
    end
  end

  module_function

  def gemspec_path
    paths = Dir.glob("*.gemspec")
    abort "Expected one gemspec, found #{paths.size}" unless paths.size == 1

    paths.fetch(0)
  end

  def specification
    path = gemspec_path
    spec = Gem::Specification.load(path)
    abort "Could not load #{path}" unless spec

    spec
  end

  def build(directory, version)
    FileUtils.mkdir_p(directory)
    source = specification
    abort "Unexpected gem version #{source.version}" unless source.version.to_s == version

    path = paths(directory, version).fetch("ruby")
    ReleaseGem.build(source, false, false, path)
    read(directory, version)
  end

  def paths(directory, version)
    {"ruby" => File.join(directory, "#{specification.name}-#{version}.gem")}
  end

  def read(directory, version)
    paths(directory, version).map { |platform, path| artifact_for(path, platform, version) }
  rescue Gem::Package::FormatError, Errno::ENOENT => error
    abort error.message
  end

  def artifact_for(path, platform, version)
    spec = Gem::Package.new(path).spec
    unless spec.name == specification.name && spec.version.to_s == version && spec.platform.to_s == platform
      abort "Unexpected gem identity in #{path}"
    end

    {platform: platform, path: path, sha: Digest::SHA256.file(path).hexdigest}
  end
end
