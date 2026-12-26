# frozen_string_literal: true

require "tempfile"

module Pray
  module CLI
    def publish_command(mode:, roots:, servers:, to: [], dry_run: false, signing_key: nil, resign: false)
      project = resolve_current_project
      dests = PublishSelect.resolve_publish_destinations(
        project.manifest.publish_remotes || [],
        PublishSelect::PublishCliDest.new(to: to, roots: roots, servers: servers),
        project_root
      )
      selections = dests.map { |dest| [dest, selected_publish_packages(project, dest.packages)] }
      # Each writer validates its own selection. Check across destinations before the first write.
      if dry_run || selections.size > 1
        selections.flat_map(&:last).uniq(&:object_id).each { |package| PackageLicense.check!(package, mode, publish: true) }
      end
      signing_key ||= ENV["PRAY_SIGNING_KEY"]&.strip
      key = Ed25519.load_key(signing_key) unless signing_key.to_s.empty?
      validate_resign!(key, dests, dry_run) if resign
      if dry_run
        print_publish_plan(selections)
        return
      end
      stats = {published: 0, unchanged: 0}
      selections.each do |dest, packages|
        filtered = project.dup
        filtered.packages = packages
        options = {dest_name: dest.name, target: dest.root || dest.server, signing_key: key, mode: mode}
        result = if dest.root
          Publish.publish_to_root(filtered, dest.root, resign: resign, **options)
        else
          Publish.publish_to_server(filtered, dest.server, **options)
        end
        stats[:published] += result[:published]
        stats[:unchanged] += result[:unchanged]
      end
      print_publish_footer(stats)
    end

    def validate_resign!(key, dests, dry_run)
      raise Error.usage("publish --resign requires a signing key") unless key
      raise Error.usage("publish --resign requires a local root destination") if dests.any?(&:server)
      raise Error.usage("publish --resign cannot be combined with --dry-run") if dry_run
    end

    def selected_publish_packages(project, listed)
      allowed = PublishRemote.allowed_publish_names(project.manifest, listed)
      selected = project.packages.select { |package| allowed.include?(package.declaration.name) }
      if selected.empty?
        raise Error.usage("no path packages to publish; remote dependencies are not published")
      end
      selected
    end

    def print_publish_plan(selections)
      selections.each do |dest, packages|
        target = dest.root || dest.server || dest.name
        packages.each do |package|
          Terminal.println_stdout(
            "publish #{package.declaration.name} #{package.spec.version} -> #{Publish.redact_publish_target(dest.name)} (#{Publish.redact_publish_target(target)})"
          )
        end
      end
    end

    def print_publish_footer(stats)
      if stats[:published].zero? && stats[:unchanged].zero?
        Terminal.println_stdout("nothing to publish")
        return
      end
      Terminal.println_stdout("#{stats[:published]} published, #{stats[:unchanged]} unchanged")
    end

    def parse_yank(args)
      undo = args.delete("--undo")
      target = {}
      positional = []
      until args.empty?
        arg = args.shift
        if %w[--root --to].include?(arg)
          value = args.shift
          if !target.empty? || value.to_s.empty? || value.start_with?("--")
            raise Error.usage("specify one --root PATH or --to NAME")
          end
          target[arg] = value
        elsif arg.start_with?("-")
          raise Error.usage("unknown yank flag: #{arg}")
        else
          positional << arg
        end
      end
      raise Error.usage("yank requires a package and version") unless positional.size == 2

      [*positional, target, undo]
    end

    def yank_command(args)
      name, version, target, undo = parse_yank(args)
      PathSafety.validate_registry_cache_identity!(name, version)
      remotes = File.exist?(manifest_path) ? Pray.parse_manifest(Pray.read_manifest_text(manifest_path)).publish_remotes : []
      root = PublishSelect.resolve_path_remote(remotes || [], target["--to"], target["--root"], project_root)
      relative = "v1/packages/#{name}.json"
      path = File.join(root, relative)
      data = JSON.parse(SourcePath.read(root, relative, "registry metadata"))
      unless data.is_a?(Hash) && data["name"] == name && data["versions"].is_a?(Array)
        raise Error.integrity("invalid registry metadata for #{name}")
      end
      row = data["versions"].find { |entry| entry.is_a?(Hash) && entry["version"] == version }
      raise Error.resolution("package #{name} has no version #{version}") unless row

      row["yanked"] = !undo
      Tempfile.create("yank", File.dirname(path)) do |file|
        file.chmod(File.stat(path).mode & 0o777)
        file.write(JSON.pretty_generate(data))
        file.flush
        File.rename(file.path, path)
      end
      Terminal.println_stdout(display("#{undo ? "unyanked" : "yanked"} #{name} #{version} in #{root}"))
    rescue JSON::ParserError
      raise Error.integrity("invalid registry metadata")
    end

    def serve_command(root:, host:, port:, stdio:, to: nil)
      raise Error.unsupported("serve --stdio is not implemented yet in pray-cli Ruby") if stdio

      Serve.run_server(root: optional_path_remote_root(to, root), host: host, port: port)
    end

    def optional_path_remote_root(to, root)
      remotes = begin
        Pray.parse_manifest(Pray.read_manifest_text(manifest_path)).publish_remotes || []
      rescue Error
        return root if to.nil?

        raise
      end
      return root if remotes.empty? && to.nil?

      cli_root = (root == ".") ? nil : root
      PublishSelect.resolve_path_remote(remotes, to, cli_root, Dir.pwd)
    end
  end
end
