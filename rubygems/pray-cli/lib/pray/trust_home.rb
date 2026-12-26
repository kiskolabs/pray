# frozen_string_literal: true

require "tmpdir"
require_relative "error"

module Pray
  module TrustHome
    module_function

    def persistent_home
      path = ENV["PRAY_USER_HOME"]
      return path if path && !path.strip.empty?

      home = ENV["HOME"]
      raise Error.manifest("HOME is not set; set PRAY_USER_HOME to configure persistent trust") unless home

      File.join(home, ".pray")
    end

    def policy_file?(path)
      entry = begin
        File.lstat(path)
      rescue Errno::ENOENT
        return false
      end
      return true if entry.file? || (entry.symlink? && File.file?(path))

      raise Error.integrity("trust.toml must resolve to a regular file")
    rescue SystemCallError
      raise Error.integrity("cannot inspect trust.toml")
    end

    def with_ephemeral_home
      persistent = persistent_home
      previous = ENV["PRAY_HOME"]
      Dir.mktmpdir("pray-ephemeral-") do |directory|
        policy = File.join(persistent, "trust.toml")
        IO.copy_stream(policy, File.join(directory, "trust.toml")) if policy_file?(policy)
        copy_entry(persistent, directory, "trust", optional: true)
        ENV["PRAY_HOME"] = directory
        yield
      ensure
        ENV["PRAY_HOME"] = previous
      end
    end

    def copy_entry(source, destination, name, optional: false)
      from = File.join(source, name)
      to = File.join(destination, name)
      begin
        stat = optional ? File.stat(from) : File.lstat(from)
      rescue Errno::ENOENT
        return if optional
        raise
      end
      return if optional && name == "trust" && !stat.directory?

      if stat.file? || (stat.symlink? && File.file?(from))
        IO.copy_stream(from, to)
      elsif stat.directory?
        Dir.mkdir(to)
        Dir.each_child(from) { |child| copy_entry(from, to, child) }
      else
        raise Error.unsupported("unsupported trust state entry: #{name}")
      end
    end
    private_class_method :copy_entry
  end
end
