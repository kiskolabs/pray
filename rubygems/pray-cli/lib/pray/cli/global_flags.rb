# frozen_string_literal: true

require "monitor"
require_relative "../trust_home"

module Pray
  module CLI
    module GlobalFlags
      INVOCATION_LOCK = Monitor.new

      module_function

      def with_flags(arguments)
        INVOCATION_LOCK.synchronize do
          remaining, environment, ephemeral, quiet, verbose = extract(arguments)
          previous = (environment.keys + %w[PRAY_QUIET PRAY_VERBOSE]).to_h { |name| [name, ENV[name]] }
          ENV.update(environment)
          Terminal.configure_output!(quiet: quiet, verbose: verbose)
          yield remaining, ephemeral
        ensure
          ENV.update(previous) if previous
        end
      end

      def extract(arguments)
        environment = {}
        remaining = []
        command = []
        option_value = false
        ephemeral = quiet = global = false
        verbose = 0

        arguments.each do |argument|
          if option_value
            remaining << argument
            option_value = false
            next
          end
          case argument
          when "--no-input" then environment["PRAY_NO_INPUT"] = "1"
          when "--trust" then environment["PRAY_TRUST_IMPORT"] = "1"
          when "--rm" then ephemeral = true
          when "--quiet", "-q" then quiet = true
          when "--verbose", "-v" then verbose += 1
          when "--global"
            if command == %w[trust list]
              remaining << argument
            else
              global = true
            end
          else
            remaining << argument
            if command.empty? && %w[--path --file-path --env --environment].include?(argument)
              option_value = true
            elsif command.length < 2
              command << argument
            end
          end
        end
        if global
          raise Error.unsupported("--global requires --trust on install or update") unless environment.key?("PRAY_TRUST_IMPORT")

          environment["PRAY_TRUST_GLOBAL"] = "1"
        end
        [remaining, environment, ephemeral, quiet, verbose]
      end
      private_class_method :extract
    end
  end
end
