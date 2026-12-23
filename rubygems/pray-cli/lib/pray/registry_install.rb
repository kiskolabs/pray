# frozen_string_literal: true

require "fileutils"
require "tmpdir"

module Pray
  module RegistryInstall
    module_function

    def install_artifact_to_cache(cache_directory, declaration, selected, artifact_bytes, source_url: nil)
      replace_directory(cache_directory) do |candidate|
        Registry.validate_and_unpack(candidate, declaration, selected, artifact_bytes, source_url: source_url)
      end
    end

    def replace_directory(destination)
      parent = File.dirname(destination)
      FileUtils.mkdir_p(parent)
      Dir.mktmpdir(".pray-", parent) do |staging|
        candidate = File.join(staging, "package")
        FileUtils.mkdir(candidate)
        yield candidate
        previous = File.join(staging, "previous")
        File.rename(destination, previous) if File.exist?(destination)
        begin
          File.rename(candidate, destination)
        rescue SystemCallError
          File.rename(previous, destination) if File.exist?(previous)
          raise
        end
      end
    end
  end
end
