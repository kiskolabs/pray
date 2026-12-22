# frozen_string_literal: true

require_relative "terminal"

module Pray
  # Only the selected commit is shared. Each pass still checks trust and the requested path.
  class ResolutionSession
    attr_reader :revisions, :catalogs

    def initialize(show_progress)
      @show_progress = show_progress
      @revisions = {}
      @catalogs = Set.new
    end

    def self.current
      Thread.current[:pray_resolution]
    end

    def self.run(json:)
      previous = current
      visible = !json && !Terminal.quiet? && (Terminal.verbose? || $stderr.tty?)
      Thread.current[:pray_resolution] = new(visible)
      yield
    ensure
      Thread.current[:pray_resolution] = previous
    end

    def self.progress(message)
      current&.progress(message)
    end

    def progress(message)
      $stderr.write(message, "\n") if @show_progress
    end
  end
end
