# frozen_string_literal: true

module Pray
  module CLI
    module Help
      WORKFLOW_COMMANDS = [
        "install [--adopt | --locked | --frozen] [--offline] [--strict]  keep locked versions, re-embed listed locals",
        "plan [--remote]                        dry-run of install: dest after patch",
        "apply                                  apply the current plan",
        "verify [--strict]                      dest managed spans versus Prayfile.lock",
        "analyze [--prayspec FILE]             measure installed text or local exports",
        "drift [--semantic]                     dest versus lock, then dest versus a fresh render",
        "render [--check]                       write dest from current inputs",
        "format, fmt                            rewrite Prayfile to recommended destination DSL"
      ].freeze
      PACKAGE_COMMANDS = [
        "add <name> [constraint] [--path PATH]  declare a package in Prayfile",
        "remove <name>                          remove a package from Prayfile",
        "update [package] [--dry-run [--diff|--json]] [--expect ID]  re-resolve packages and git sources within constraints",
        "unlock <package>                       clear a locked package pin",
        "vendor                                 copy resolved packages locally",
        "clean                                  remove local cache and vendor trees"
      ].freeze
      DISTRIBUTION_COMMANDS = [
        "yank <package> <version> [--root PATH|--to NAME] [--undo]",
        "license                                inspect locked licenses and notices",
        "publish [--root PATH|--server URL|--to NAME] [--dry-run] [--signing-key PATH] [--resign] [--strict|--metadata-only]",
        "login --server URL --email EMAIL",
        "serve [--root PATH | --to NAME] [--host HOST] [--port PORT] [--stdio]",
        "sync [--root PATH] [--peer URL ...]",
        "confess <package> | --from-lock SPAN_ID [--accepted|--rejected]"
      ].freeze
      TRUST_COMMANDS = [
        "trust list|show|add-key|remove-key|set-signed|set-require-signed-packages|set-allow|import-repo|import-registry|check"
      ].freeze
      INSPECT_COMMANDS = [
        "list                                   list declared packages",
        "search <query> [--source|--root|--url]  find packages in a distribution index",
        "upstream recover <package> [--from PATH] restore a locked Git fork base",
        "outdated [--remote]                    show constraint vs resolved versions",
        "explain <package>                      show why a package was selected",
        "tree                                   print the dependency tree"
      ].freeze
      META_COMMANDS = [
        "init [--targets tool_a,tool_b]         create a starter Prayfile",
        "prayer init [name] [--path DIR]       scaffold a local prayer",
        "repo init                              scaffold a distribution root",
        "manifest                               print canonical Prayfile JSON",
        "package [--strict|--metadata-only]     build a distributable prayer archive",
        "version | -V | --version               print the pray CLI version"
      ].freeze
      GLOBAL_OPTIONS = [
        "--no-input            disable prompts",
        "-q, --quiet           suppress non-error status stdout",
        "-v, --verbose         extra status detail on stdout",
        "--rm                  use an ephemeral home directory",
        "--trust [--global]    import trust on first use"
      ].freeze
      COMMAND_HELP = {
        "install" => <<~TEXT.strip,
          keep locked package versions and re-embed listed local compose sources

          Usage: pray install [--adopt | --locked | --frozen] [--offline] [--strict]

          Install renders dest and writes Prayfile.lock. Package versions stay at the lock.
          Listed local compose files are re-embedded and their span checksums refresh.
          A path package with spec.upstream copies upstream files when the path tree has no content yet.
          Use pray update to re-resolve package versions and git sources.
          Use pray plan to preview a write.

          --adopt    keep edits and deletions on first Git fork import.
          Use only if each commit pin is the exact source of your copy.
          --locked   require an existing lockfile
          --frozen   fail if dest or lock would change
          --offline  use cache only
          --strict   reject yanked package versions
        TEXT
        "verify" => <<~TEXT.strip,
          compare dest managed spans versus Prayfile.lock

          Usage: pray verify [--strict]

          Read-only integrity check. It does not compare dest to a fresh render from current sources.
          A changed local compose file is clean here when dest and lock still match.
          Use pray drift to compare dest with a fresh render. Use pray plan to preview a write.

          Without --strict, orphan-marker warnings print to stderr but exit 0.
          With --strict, any finding fails with exit code 6.
        TEXT
        "analyze" => "measure installed text or local exports\n\nUsage: pray analyze [--prayspec FILE] [--config FILE] [--frequency] [--json | --format json|text|counts|jsonl|csv]\n\nUse --frequency for complete rankings. CSV and JSONL select them automatically.\nUse --format counts to omit text, paths and case names from successful reports.",
        "drift" => <<~TEXT.strip,
          compare dest versus Prayfile.lock, then dest versus a fresh render

          Usage: pray drift [--semantic]

          Read-only finding report from current packages and listed local files. Not a line diff.
          Exits with code 6 when drift is found.
          Use pray plan to preview a write. Use pray verify for dest versus lock alone.
        TEXT
        "render" => <<~TEXT.strip,
          write dest from current inputs

          Usage: pray render [--check]

          Without --check, render writes dest. It does not write Prayfile.lock.
          Use pray plan to preview a write.
          --check writes nothing. It fails when render would change dest.
        TEXT
        "format" => <<~TEXT.strip,
          rewrite Prayfile to recommended destination DSL

          Usage: pray format
                 pray fmt
        TEXT
        "fmt" => <<~TEXT.strip,
          rewrite Prayfile to recommended destination DSL

          Usage: pray format
                 pray fmt
        TEXT
        "update" => <<~TEXT.strip,
          re-resolve package versions and git sources within current constraints

          Usage: pray update [package] [--latest] [--dry-run [--diff|--json]] [--expect ID]

          Refresh all packages and Git sources, or unlock only the named package.
          When a branded path fork conflicts, reset conflicting content to the locked upstream,
          run update --latest, re-apply overlays, then bump the fork version.

          Run pray install to re-embed local compose files.
          --latest allows the latest package versions and updates exact spec.upstream pins.
          --dry-run prints a plan ID even with --quiet. It does not update project files.
          --dry-run --json prints the plan and ID without file contents. Omit --diff.
          --diff requires --dry-run and shows up to 20 fork files and 64 KiB of changes.
          --expect ID checks 24 lowercase hex digits before applying or previewing the update.
        TEXT
        "plan" => <<~TEXT.strip,
          preview what install or apply would write after patch

          Usage: pray plan [--remote]

          This is the dry-run of a write. It does not write dest or the lock.
        TEXT
        "apply" => "materialize the current resolution plan\n\nUsage: pray apply",
        "add" => <<~TEXT.strip,
          declare a package in Prayfile

          Usage: pray add <name> [constraint] [--path PATH]
        TEXT
        "remove" => "remove a package from Prayfile\n\nUsage: pray remove <name>",
        "unlock" => "clear a locked package pin\n\nUsage: pray unlock <package>",
        "vendor" => "copy resolved packages locally\n\nUsage: pray vendor",
        "clean" => "remove local cache and vendor trees, or only unused registry entries\n\nUsage: pray clean [--unused]",
        "publish" => <<~TEXT.strip,
          upload path packages to a registry or local root
          Usage: pray publish [--root PATH] [--server URL ...] [--to NAME] [--dry-run] [--signing-key PATH] [--resign] [--strict|--metadata-only]

          Without destination flags, use Prayfile publish remotes.
          --signing-key PATH or PRAY_SIGNING_KEY selects a 32-byte raw Ed25519 seed file.
          --resign rebuilds and signs selected local releases, including unchanged versions.
          --dry-run prints the plan. Live runs report published and unchanged counts.
          Global -q/--quiet suppresses this stdout; -v/--verbose adds artifact paths.
        TEXT
        "login" => <<~TEXT.strip,
          authenticate to a registry server

          Usage: pray login --server URL --email EMAIL
        TEXT
        "serve" => <<~TEXT.strip,
          run a local registry server

          Usage: pray serve [--root PATH | --to NAME] [--host HOST] [--port PORT] [--stdio]
        TEXT
        "sync" => <<~TEXT.strip,
          sync packages with peer registries

          Usage: pray sync [--root PATH] [--peer URL ...]
        TEXT
        "confess" => <<~TEXT.strip,
          record an acceptance or rejection for a package confession

          Usage: pray confess <package> | --from-lock SPAN_ID [--accepted|--rejected]
        TEXT
        "trust" => <<~TEXT.strip,
          manage client trust policy for remote sources

          Usage: pray trust <subcommand>

          Subcommands: list, show, add-key, remove-key, set-signed, set-require-signed-packages, set-allow, import-repo, import-registry, check
        TEXT
        "list" => "list declared packages\n\nUsage: pray list",
        "search" => "search a distribution index for package names\n\nUsage: pray search <query> [--source NAME | --root PATH | --url URL]\n\nMatches package names by case-insensitive substring. Summaries are unverified catalog claims.",
        "upstream" => "Usage: pray upstream recover <package> [--from PATH]",
        "outdated" => <<~TEXT.strip,
          show constraint vs resolved versions

          Usage: pray outdated [--remote]

          Path-fork files that differ from the locked upstream are listed.
        TEXT
        "explain" => <<~TEXT.strip,
          show why a package was selected

          Usage: pray explain <package>
        TEXT
        "tree" => "print the dependency tree\n\nUsage: pray tree",
        "init" => <<~TEXT.strip,
          create a starter Prayfile

          Usage: pray init [--targets tool_a,tool_b]
        TEXT
        "prayer" => <<~TEXT.strip,
          scaffold a local prayer under a path source

          Usage: pray prayer init [name] [--path DIR]

          With a Prayfile, writes <name>/ under the path source directory without a version.
          The default directory is prayers/. Use --path to choose another.
          Declares pray "<source>/<name>" once, such as pray "local/project", inside compose when a compose block exists.
          The default name is project. The name v1 is reserved for the distribution layout.
          Named prayers may sit beside prayers/v1/. Keep sources under prayers/<name>/.
          Without a Prayfile, writes a versioned package spec in the current directory.
          Add spec.version before pray package or pray publish.
          A compose file such as .agents/project.md remains a shortcut for one local file.
        TEXT
        "repo" => <<~TEXT.strip,
          scaffold a distribution root

          Usage: pray repo init

          Writes prayers/v1/. Git install discovers that catalog. Named prayers may sit beside v1/.
          Keep sources under prayers/<name>/.
        TEXT
        "manifest" => "print canonical Prayfile JSON\n\nUsage: pray manifest",
        "license" => "Usage: pray license\nRead installed licenses and notices offline.",
        "yank" => "Usage: pray yank <package> <version> [--root PATH|--to NAME] [--undo]",
        "package" => "Usage: pray package [--strict|--metadata-only]\nList LICENSE or LICENSE-* for a declared license.\n--strict applies publish checks and detects omitted notices.\n--metadata-only permits an identifier without packaged text.",
        "version" => <<~TEXT.strip,
          print the pray CLI version

          Usage: pray version
                 pray -V | --version
        TEXT
        "token" => "Usage: pray token create|revoke [options]\nUse the Rust CLI to manage publish tokens.",
        "completion" => "Usage: pray completion bash|zsh|fish\nUse the Rust CLI to generate shell completion scripts.",
        "upgrade" => "Usage: pray upgrade\nUse the Rust CLI for self-upgrade. Update the Ruby gem with gem update pray-cli.",
        "help" => <<~TEXT.strip
          show help for pray or one command

          Usage: pray help [command]
                 pray [command] --help
        TEXT
      }.freeze

      module_function

      def print_concise_help
        puts "Usage: pray [OPTIONS] <COMMAND>\n\n"
        puts "Declare shared instructions in Prayfile, lock versions, and render tool-specific output."
        puts
        puts "Getting started:"
        %w[init install plan apply verify].each { |command| puts "  pray #{command}" }
        puts
        print_command_groups
        puts
        puts "Options:"
        GLOBAL_OPTIONS.each { |line| puts "  #{line}" }
        puts
        puts "See 'pray help <command>' or 'pray <command> --help' for details on a command."
      end

      def print_command_help(command)
        text = COMMAND_HELP[command]
        return false unless text

        puts text
        true
      end

      def print_command_groups
        print_group("Workflow", WORKFLOW_COMMANDS)
        puts
        print_group("Packages", PACKAGE_COMMANDS)
        puts
        print_group("Distribution", DISTRIBUTION_COMMANDS)
        puts
        print_group("Trust", TRUST_COMMANDS)
        puts
        print_group("Inspect", INSPECT_COMMANDS)
        puts
        print_group("Meta", META_COMMANDS)
      end

      def print_group(title, lines)
        puts "#{title}:"
        lines.each { |line| puts "  #{line}" }
      end
    end
  end
end
