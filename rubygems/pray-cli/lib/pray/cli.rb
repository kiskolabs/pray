# frozen_string_literal: true

require "fileutils"

require_relative "invocation"
require_relative "resolution_session"
require_relative "cache_clean"
require_relative "cli/global_flags"
require_relative "cli/parse"
require_relative "cli/help"
require_relative "cli/suggest"
require_relative "cli/helpers"
require_relative "cli/commands/init"
require_relative "cli/commands/init_prayer_manifest"
require_relative "cli/commands/analyze"
require_relative "cli/commands/init_prayer"
require_relative "cli/commands/workflow"
require_relative "cli/commands/upstream"
require_relative "cli/commands/update_latest"
require_relative "cli/commands/update"
require_relative "cli/commands/packages"
require_relative "cli/commands/search"
require_relative "cli/commands/distribution"
require_relative "cli/commands/trust"
require_relative "cli/commands/auth"
require_relative "cli/commands/meta"
require_relative "cli/commands/licenses"

module Pray
  module CLI
    MANIFEST_PATH = "Prayfile"
    LOCKFILE_PATH = "Prayfile.lock"

    def run(arguments)
      previous_context = Invocation.context
      GlobalFlags.with_flags(arguments) do |remaining, ephemeral|
        previous_context = Invocation.context
        remaining = Invocation.initialize(remaining)
        next if maybe_print_help(remaining)

        command = parse_command(remaining)
        operation = -> { ephemeral ? TrustHome.with_ephemeral_home { execute(command) } : execute(command) }
        if %i[update plan install apply add remove unlock render outdated].include?(command.first)
          ResolutionSession.run(json: remaining.include?("--json"), &operation)
        else
          operation.call
        end
      ensure
        Invocation.context = previous_context
      end
    end

    def execute(command)
      name, flags = command
      return dispatch(command) if name == :install && flags[:frozen]

      check = case name
      when :render then flags[:check]
      when :verify, :drift, :analyze then true
      end
      if check
        Transaction.check(Invocation.invocation_context.project_root) { dispatch(command) }
      elsif %i[install apply unlock add remove render plan].include?(name)
        Transaction.run(Invocation.invocation_context.project_root) { dispatch(command) }
      else
        dispatch(command)
      end
    end
    private :execute

    def maybe_print_help(arguments)
      if arguments.empty?
        Help.print_concise_help
        return true
      end

      if arguments.length == 1 && %w[help -h --help].include?(arguments[0])
        Help.print_concise_help
        return true
      end

      if arguments[0] == "help"
        target = arguments[1] || ""
        if target.empty? || %w[-h --help].include?(target)
          Help.print_concise_help
          return true
        end
        return true if Help.print_command_help(target)

        raise Error.usage(Suggest.unknown_command_message(target))
      end

      help_position = arguments.index { |argument| %w[--help -h].include?(argument) }
      if help_position
        if help_position.zero?
          Help.print_concise_help
          return true
        end
        command = arguments[0]
        return true if Help.print_command_help(command)

        raise Error.usage("unknown command: #{command}")
      end

      false
    end

    def dispatch(command)
      case command
      in [:analyze, args] then analyze_command(args)
      in [:manifest] then manifest_command
      in [:init, targets] then init_command(targets)
      in [:prayer_init, name, directory] then prayer_init_command(name, directory)
      in [:repo_init] then repo_init_command
      in [:install, flags] then install_command(flags, repair_legacy: true)
      in [:add, add_args] then add_command(**add_args)
      in [:remove, name] then remove_command(name)
      in [:update, arguments] then update_command(arguments)
      in [:upstream_recover, name, backup] then upstream_recover_command(name, backup)
      in [:unlock, name] then unlock_command(name)
      in [:render, flags] then render_command(flags)
      in [:plan, arguments] then plan_command(arguments)
      in [:apply] then install_command({locked: false, frozen: false, offline: false})
      in [:verify, flags] then verify_command(flags)
      in [:drift, flags] then drift_command(flags)
      in [:format] then format_command
      in [:package, mode] then package_command(mode)
      in [:license] then license_command
      in [:yank, args] then yank_command(args)
      in [:publish, publish_args] then publish_command(**publish_args)
      in [:unsupported, name] then raise Error.unsupported("#{name} is not implemented yet in pray-cli Ruby")
      in [:serve, serve_args] then serve_command(**serve_args)
      in [:login, login_args] then login_command(**login_args)
      in [:confess, confess_args] then confess_command(**confess_args)
      in [:sync, sync_args] then sync_command(**sync_args)
      in [:list] then list_command
      in [:search, search_args] then search_command(**search_args)
      in [:outdated, arguments] then outdated_command(arguments)
      in [:explain, name] then explain_command(name)
      in [:vendor] then vendor_command
      in [:clean, options] then clean_command(**options)
      in [:tree] then tree_command
      in [:trust_list, options] then trust_list_command(**options)
      in [:trust_show] then trust_show_command
      in [:trust_add_key, {key:, **options}] then trust_add_key_command(key, **options)
      in [:trust_remove_key, {key:, **options}] then trust_remove_key_command(key, **options)
      in [:trust_set_signed, options] then trust_set_signed_command(**options)
      in [:trust_set_packages, {match_prefix:, enabled:}] then Trust.set_require_signed_packages(match_prefix, enabled)
      in [:trust_set_allow, options] then trust_set_allow_command(**options)
      in [:trust_import_repo, {source_url:, **options}] then trust_import_repo_command(source_url, **options)
      in [:trust_import_registry, {source_url:, **options}] then trust_import_registry_command(source_url, **options)
      in [:trust_check, source] then trust_check_command(source)
      in [:version] then version_command
      end
    end

    extend self
  end
end
