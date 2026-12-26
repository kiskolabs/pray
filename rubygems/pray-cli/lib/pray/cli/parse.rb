# frozen_string_literal: true

require_relative "parse_trust"
require_relative "parse_auth"

module Pray
  module CLI
    def parse_command(arguments)
      arguments = arguments.dup
      return [:analyze, arguments.drop(1)] if arguments.first == "analyze"
      return parse_upstream_command(arguments.drop(1)) if arguments.first == "upstream"

      return parse_release(arguments) if %w[package publish yank license].include?(arguments.first)

      flags = {
        check: extract_flag!(arguments, "--check"),
        strict: extract_flag!(arguments, "--strict"),
        semantic: extract_flag!(arguments, "--semantic"),
        locked: extract_flag!(arguments, "--locked"),
        frozen: extract_flag!(arguments, "--frozen"),
        offline: extract_flag!(arguments, "--offline"),
        targets: []
      }
      flags[:locked] ||= flags[:frozen]
      command = arguments.shift
      raise Error.usage("pray requires a command; run pray --help") unless command

      if arguments.include?("--adopt") && command != "install"
        raise Error.usage("--adopt is only valid for install")
      end
      case command
      when "token", "completion", "upgrade" then raise Error.unsupported("use the Rust CLI for pray #{command}")
      when "manifest" then [:manifest]
      when "init"
        targets = []
        while (argument = arguments.shift)
          if argument == "--targets"
            targets = arguments.shift.to_s.split(",").map(&:strip).reject(&:empty?)
          end
        end
        [:init, targets]
      when "prayer"
        raise Error.unsupported("prayer requires init") unless arguments.shift == "init"

        [:prayer_init, *parse_prayer_init_arguments(arguments)]
      when "repo"
        raise Error.unsupported("repo requires init") unless arguments.shift == "init"

        [:repo_init]
      when "install"
        flags[:adopt] = true if extract_flag!(arguments, "--adopt")
        if flags[:check] || flags[:semantic] || !arguments.empty?
          raise Error.usage("unexpected install argument. Run pray help install.")
        end
        [:install, flags]
      when "add" then [:add, parse_add_arguments(arguments)]
      when "remove" then [:remove, arguments.shift]
      when "update" then [:update, arguments]
      when "unlock" then [:unlock, arguments.shift]
      when "render" then [:render, flags]
      when "plan" then [:plan, arguments]
      when "apply" then [:apply]
      when "verify" then [:verify, flags]
      when "drift" then [:drift, flags]
      when "format", "fmt" then [:format]
      when "login" then [:login, parse_login_arguments(arguments)]
      when "serve" then [:serve, parse_serve_arguments(arguments)]
      when "confess" then [:confess, parse_confess_arguments(arguments)]
      when "list" then [:list]
      when "search" then [:search, parse_search_arguments(arguments)]
      when "outdated" then [:outdated, arguments]
      when "explain" then [:explain, arguments.shift]
      when "vendor" then [:vendor]
      when "clean" then [:clean, parse_clean_arguments(arguments, flags)]
      when "tree" then [:tree]
      when "sync" then [:sync, parse_sync_arguments(arguments)]
      when "trust" then parse_trust_command(arguments)
      when "version", "-V", "--version" then [:version]
      else
        raise Error.usage(Suggest.unknown_command_message(command))
      end
    end

    def parse_prayer_init_arguments(arguments)
      name = nil
      directory = nil
      while (argument = arguments.shift)
        if argument == "--path"
          directory = arguments.shift
          if directory.nil? || directory.start_with?("-")
            raise Error.usage("--path requires a directory")
          end
        elsif argument.start_with?("-")
          raise Error.unsupported("unexpected prayer argument: #{argument}")
        elsif name.nil?
          name = argument
        else
          raise Error.unsupported("unexpected prayer argument: #{argument}")
        end
      end
      [name, directory]
    end

    def extract_flag!(arguments, flag)
      found = arguments.include?(flag)
      arguments.reject! { |argument| argument == flag }
      found
    end

    def parse_clean_arguments(arguments, flags)
      if flags.values_at(:check, :strict, :semantic, :locked, :frozen, :offline).any?
        raise Error.unsupported("unknown clean flag")
      end

      unused = false
      arguments.each do |argument|
        if argument == "--unused" && !unused
          unused = true
        elsif argument.start_with?("--")
          raise Error.unsupported("unknown clean flag: #{argument}")
        else
          raise Error.unsupported("unexpected clean argument: #{argument}")
        end
      end
      {unused: unused}
    end

    def parse_search_arguments(arguments)
      options = {query: nil, source: nil, root: nil, url: nil}
      while (argument = arguments.shift)
        case argument
        when "--source" then options[:source] = search_option_value(arguments, argument)
        when "--root" then options[:root] = search_option_value(arguments, argument)
        when "--url" then options[:url] = search_option_value(arguments, argument)
        when /^--/ then raise Error.usage("unknown search flag: #{argument}")
        else
          raise Error.usage("unexpected search argument: #{argument}") if options[:query]

          options[:query] = argument
        end
      end
      raise Error.usage("search requires a query") unless options[:query]

      options
    end

    def search_option_value(arguments, flag)
      value = arguments.shift
      raise Error.usage("#{flag} requires a value") unless value && !value.start_with?("--")

      value
    end

    def parse_add_arguments(arguments)
      name = arguments.shift
      raise Error.unsupported("add requires a package name") unless name

      constraint = nil
      path = nil
      while (argument = arguments.shift)
        case argument
        when "--path"
          path = arguments.shift
        else
          constraint ||= argument
        end
      end
      {name: name, constraint: constraint, path: path}
    end

    def parse_release(arguments)
      command = arguments.shift
      return [:yank, arguments] if command == "yank"
      return [:license] if command == "license" && arguments.empty?
      raise Error.usage("license takes no arguments") if command == "license"

      strict = arguments.delete("--strict")
      metadata = arguments.delete("--metadata-only")
      raise Error.usage("--strict cannot be combined with --metadata-only") if strict && metadata

      mode = strict ? :strict : :standard
      mode = :metadata if metadata
      return [:publish, parse_publish_arguments(arguments).merge(mode: mode)] if command == "publish"
      raise Error.usage("unexpected package argument: #{arguments.first}") unless arguments.empty?

      [:package, mode]
    end

    def parse_publish_arguments(arguments)
      roots = []
      servers = []
      to = []
      dry_run = false
      signing = {}
      while (argument = arguments.shift)
        case argument
        when "--root", "--server", "--to"
          value = arguments.shift
          raise Error.usage("#{argument} requires a value") if !value || value.start_with?("--")

          {"--root" => roots, "--server" => servers, "--to" => to}.fetch(argument) << value
        when "--dry-run"
          dry_run = true
        when "--resign"
          signing[:resign] = true
        when "--signing-key"
          value = arguments.shift
          if value.to_s.empty? || value.start_with?("--")
            raise Error.usage("publish requires a path after --signing-key")
          end
          signing[:signing_key] = value
        else
          raise Error.unsupported("unexpected publish argument: #{argument}")
        end
      end
      {roots: roots, servers: servers, to: to, dry_run: dry_run, **signing}
    end

    def parse_serve_arguments(arguments)
      options = {root: ".", to: nil, host: "127.0.0.1", port: 7429, stdio: false}
      while (argument = arguments.shift)
        case argument
        when "--root" then options[:root] = arguments.shift
        when "--to" then options[:to] = arguments.shift
        when "--host" then options[:host] = arguments.shift
        when "--port" then options[:port] = Integer(arguments.shift)
        when "--stdio" then options[:stdio] = true
        else
          raise Error.unsupported("unexpected serve argument: #{argument}")
        end
      end
      options
    end
  end
end
