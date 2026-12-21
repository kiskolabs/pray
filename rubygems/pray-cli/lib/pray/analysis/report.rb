# frozen_string_literal: true

require_relative "metrics"

module Pray
  module Analysis
    class Report
      def initialize(name, options, budget)
        @options = options
        @budget = budget
        @name = name
        @documents = []
        @skipped = []
        @total = Metrics.new(options)
        @stats = []
        @frequency = Frequency.new(name, options) if options.key?("frequency")
      end

      def add(path, text, export: nil, compose: false)
        @budget.accept(text.bytesize)
        unless text.valid_encoding?
          raise Error.render("frequency export requires UTF-8 documents") if @frequency
          @skipped << path
          return
        end
        parts = sentences(text, compose)
        return @frequency.add(path, export, parts) if @frequency
        stats = Metrics.new(@options)
        [stats, @total].each { |counter| counter.add(parts, @documents.size, text.bytesize) }
        entry = stats.output.merge("path" => path)
        entry["export"] = export if export
        @documents << entry
        @stats << stats if @options["modules"].include?("keywords")
      end

      def output
        return @frequency if @frequency
        reach = Hash.new(0)
        @stats.each { |stats| stats.words.each_key { |key| reach[key] += 1 } }
        @stats.each_with_index do |stats, i|
          @documents[i]["keywords"] = stats.keywords(reach, @documents.size)
        end
        {"name" => @name, "documents" => @documents, "skipped" => @skipped, "total" => @total.output}
      end

      private

      WORD = /[\p{Alphabetic}\p{N}][\p{Alphabetic}\p{N}\u0300-\u036f]*/
      WITH_GAPS = /#{WORD}|[^\p{Alphabetic}\p{N}]+/

      def original(piece, start_column, spans)
        leading = piece[/\A[ \t\f\v]*/].bytesize
        finish = piece.bytesize
        finish -= 1 while [9, 11, 12, 13, 32].include?(piece.getbyte(finish - 1))
        spans.each do |span|
          span[0] -= leading
          span[1] -= leading
        end
        [piece.byteslice(leading, finish - leading), start_column + leading, spans]
      end

      def sentences(text, compose)
        parts = []
        text.each_line.with_index(1) do |line, number|
          next if compose && line.strip.match?(/\A<!-- pray:(?:[A-Za-z0-9]+|0 ignore-comments) -->\z/)

          column = 1
          line.scan(/[^.!?。！？\r\n]+[.!?。！？\r]?|[.!?。！？\r]/) do |piece|
            words = []
            spans = [] if @frequency
            start_column = column
            offset = 0
            pattern = @frequency ? WITH_GAPS : WORD
            piece.scan(pattern) do |word|
              if @frequency
                start = offset
                at = column
                offset += word.bytesize
                column += word.length
                next unless word.match?(/[\p{Alphabetic}\p{N}]/)
              end
              next unless @options["numbers"] || word.match?(/\p{Alphabetic}/)

              @budget.token
              words << (@options["case_sensitive"] ? word : word.downcase)
              spans << [start, offset, at] if @frequency
            end
            next if words.empty?
            parts << if @frequency
              [number, words, *original(piece, start_column, spans)]
            else
              [number, words]
            end
          end
        end
        parts
      end
    end
  end
end
