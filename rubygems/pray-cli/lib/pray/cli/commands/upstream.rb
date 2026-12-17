# frozen_string_literal: true

module Pray
  module CLI
    def parse_upstream_command(arguments)
      action, name, flag, path, extra = arguments
      if action != "recover" || name.nil? || name.start_with?("-") ||
          (flag && (flag != "--from" || path.nil? || path.empty? || extra))
        raise Error.usage("Usage: pray upstream recover <package> [--from PATH]")
      end

      [:upstream_recover, name, path]
    end

    def upstream_recover_command(name, backup)
      manifest = Pray.parse_manifest(Pray.read_manifest_text(manifest_path))
      lockfile = ensure_existing_lockfile(lockfile_path)
      GitFork.recover(Invocation.project_root, manifest, lockfile, name, backup)
      Terminal.println_stdout("Recovered locked Git base for #{name}")
    end
  end
end
