# frozen_string_literal: true

module Pray
  module GitUpstreamObjects
    include ResourceLimits

    module_function

    def git(directory, *arguments, protocol: "", isolated: false, input: "", limit: MAX_ARCHIVE_TOTAL_BYTES)
      env = GitRun.git_env(
        "GIT_NO_LAZY_FETCH" => "1", "GIT_NO_REPLACE_OBJECTS" => "1", "GIT_TERMINAL_PROMPT" => "0",
        "GIT_ALLOW_PROTOCOL" => protocol, "GIT_CEILING_DIRECTORIES" => File.dirname(directory)
      )
      if isolated
        env.merge!("GIT_CONFIG_PARAMETERS" => nil, "GIT_CONFIG_COUNT" => "0",
          "GIT_CONFIG_GLOBAL" => File::NULL, "GIT_CONFIG_NOSYSTEM" => "1")
      end
      Open3.popen2(
        env, "git", "-c", "protocol.ext.allow=never", "-c", "gc.auto=0",
        "-C", directory, *arguments, err: File::NULL
      ) do |stdin, stdout, child|
        # Git can fill its output pipe while it still expects object IDs on stdin.
        writer = if input.empty?
          stdin.close
          nil
        else
          Thread.new do # rubocop:disable ThreadSafety/NewThread
            stdin.binmode
            stdin.write(input)
          rescue Errno::EPIPE
            nil
          ensure
            stdin.close
          end
        end
        stdout.binmode
        output = stdout.read(limit + 1) || "".b
        if output.bytesize > limit
          begin
            Process.kill("KILL", child.pid)
          rescue Errno::ESRCH
            # The process finished after it wrote the last bytes.
          end
          writer&.join
          raise Error.integrity("Git upstream exceeds package output limits")
        end
        writer&.value
        return output if child.value.success?

        raise Error.resolution("Git upstream could not complete git #{arguments.first}")
      end
    rescue Errno::ENOENT
      raise Error.unsupported("git is required for Git upstreams")
    end

    def init(directory, commit)
      format = (commit.length == 64) ? "sha256" : "sha1"
      git(File.dirname(directory), "init", "--bare", "--template=", "--object-format=#{format}", directory)
    end

    def fetch(directory, source, revision, local: false, refetch: false)
      flags = []
      flags << "--unshallow" if !local && File.file?(File.join(directory, "shallow"))
      flags << "--refetch" if refetch
      git(directory, "fetch", "--no-tags", "--no-auto-gc", "--no-recurse-submodules", "--no-filter",
        *flags, "--", source, revision, protocol: local ? "file" : network_protocols, isolated: local)
    rescue Error => error
      raise Error.resolution("could not fetch Git revision #{revision}: #{error.message}")
    end

    def network_protocols
      allowed = %w[file git http https ssh]
      (allowed & ENV.fetch("GIT_ALLOW_PROTOCOL", allowed.join(":")).split(":")).join(":")
    end

    def tree(directory, commit, path)
      target = "#{commit}:#{path}"
      unless git(directory, "cat-file", "-t", target).strip == "tree"
        raise Error.integrity("Git upstream path #{path} is not a directory")
      end

      listing = git(directory, "ls-tree", "-r", "-z", "-l", "--full-tree", target)
      entries = parse_listing(listing)
      return {} if entries.empty?

      request = entries.values.map { |object, _size| "#{object}\n" }.join
      response = git(directory, "cat-file", "--batch", input: request, limit: MAX_ARCHIVE_TOTAL_BYTES + (entries.size * 90))
      read_blobs(entries, response)
    end

    def parse_listing(listing)
      entries = {}
      total = 0
      listing.each_line("\0") do |record|
        header, path = record.delete_suffix("\0").force_encoding(Encoding::UTF_8).split("\t", 2)
        unless path&.valid_encoding? && record.end_with?("\0") && record.bytesize <= 65_536 && entries.size < MAX_ARCHIVE_ENTRIES
          raise Error.integrity("invalid Git upstream directory listing or package limits exceeded")
        end

        GitUpstreamDeclaration.validate_path!(path)
        mode, type, object, size = header.split
        unless %w[100644 100755].include?(mode) && type == "blob"
          raise Error.integrity("Git upstream entry #{path} is not a regular file")
        end
        if path.split("/").any? { |part| part.downcase.end_with?(".prayspec") } || entries.key?(path)
          raise Error.integrity("invalid Git upstream file #{path}")
        end
        GitUpstreamDeclaration.validate_commit!(object)
        unless size&.match?(/\A\d+\z/)
          raise Error.resolution("Git upstream object for #{path} is unavailable")
        end

        size = size.to_i
        total += size
        if size > MAX_ARCHIVE_ENTRY_BYTES || total > MAX_ARCHIVE_TOTAL_BYTES
          raise Error.integrity("Git upstream file #{path} exceeds package limits")
        end

        entries[path] = [object, size]
      end
      entries
    end

    def read_blobs(entries, response)
      cursor = 0
      entries.to_h do |path, (object, size)|
        header = "#{object} blob #{size}\n"
        start = cursor + header.bytesize
        unless response.byteslice(cursor, header.bytesize) == header && response.getbyte(start + size) == 10
          raise Error.resolution("Git upstream object for #{path} is unavailable")
        end

        cursor = start + size + 1
        [path, response.byteslice(start, size)]
      end
    end
  end
end
