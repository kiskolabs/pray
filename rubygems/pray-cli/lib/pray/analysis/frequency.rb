# frozen_string_literal: true

module Pray
  module Analysis
    class Frequency
      UNITS = %w[words sentences phrases].freeze
      DEFAULTS = {
        "units" => UNITS, "min_count" => 1, "max_count" => nil, "limit" => nil,
        "min_words" => 1, "order" => "frequency", "locations" => true, "originals" => true
      }.freeze

      def self.options(settings)
        raw = settings.fetch("frequency", {})
        Analysis.invalid! unless raw.is_a?(Hash) && (raw.keys - DEFAULTS.keys - ["ngrams"]).empty?
        options = DEFAULTS.merge("ngrams" => [settings.fetch("ngram")]).merge(raw)
        check_units(options)
        %w[locations originals].each { |key| Analysis.invalid! unless [true, false].include?(options[key]) }
        check_bounds(options)
        Analysis.invalid! unless %w[frequency excess_words].include?(options["order"])
        Analysis.invalid! if settings["redact"]
        options
      end

      def self.check_units(options)
        units = options["units"]
        Analysis.invalid! unless Analysis.selection?(units) && (units - UNITS).empty?
        sizes = options["ngrams"]
        Analysis.invalid! unless sizes.is_a?(Array) && !sizes.empty? && sizes.uniq == sizes &&
          sizes.all? { |n| n.is_a?(Integer) && n.between?(2, 5) }
      end

      def self.check_bounds(options)
        %w[min_count min_words max_count limit].each do |key|
          value = options[key]
          next if %w[max_count limit].include?(key) && value.nil?
          Analysis.invalid! unless value.is_a?(Integer) && value.between?(1, 250_000)
        end
        Analysis.invalid! if options["min_count"] > (options["max_count"] || 250_000)
      end

      def initialize(name, settings)
        @name = name
        @options = settings.fetch("frequency")
        @stop = settings["stop_words"].to_set
        @documents = []
        @segments = []
      end

      def add(path, export, parts)
        index = @documents.size
        @documents << {"path" => path, "export" => export}
        parts.each { |part| @segments << [index, *part] }
      end

      def each
        @options["units"].each do |unit|
          widths = {"words" => [1], "sentences" => [0], "phrases" => @options["ngrams"]}
          widths.fetch(unit).each do |width|
            ranked(width) { |key, hits, total| yield row(unit, width, key, hits, total) }
          end
        end
      end

      private

      def group_hits(width)
        groups = Hash.new { |hash, key| hash[key] = [] }
        @segments.each do |doc, line, words, piece, column, spans|
          if width.zero?
            groups[words.join(" ")] << [doc, line, column, piece]
          else
            words.each_cons(width).with_index do |words_in_window, i|
              start, _, at = spans[i]
              finish = spans[i + width - 1][1]
              groups[words_in_window.join(" ")] << [doc, line, at, piece.byteslice(start, finish - start)]
            end
          end
        end
        groups
      end

      def ranked(width)
        groups = group_hits(width)
        total = groups.values.sum(&:size)
        groups.select! do |key, hits|
          hits.size.between?(@options["min_count"], @options["max_count"] || total) &&
            (width != 1 || !@stop.include?(key))
        end
        groups.select! { |key, _| key.count(" ") + 1 >= @options["min_words"] } if width.zero?
        weighted = width.zero? && @options["order"] == "excess_words"
        rows = groups.sort_by do |key, hits|
          score = weighted ? (key.count(" ") + 1) * (hits.size - 1) : hits.size
          [-score, key]
        end
        rows.first(@options["limit"] || rows.size).each { |key, hits| yield key, hits, total }
      end

      def literal_equal?(hits)
        first = hits.first.last
        hits.all? { |hit| hit.last == first }
      end

      def row(unit, width, key, hits, total)
        documents = []
        locations = []
        originals = []
        variants = {}
        previous = nil
        hits.each do |doc, line, column, raw|
          if previous != doc
            documents << @documents[doc].merge("count" => 0)
            previous = doc
          end
          documents.last["count"] += 1
          variant = nil
          if @options["originals"]
            variant = variants[raw] ||= originals.push([raw, 0]).size - 1
            originals[variant][1] += 1
          end
          locations << [documents.size - 1, line, column, variant] if @options["locations"]
        end
        words = width.zero? ? key.count(" ") + 1 : width
        {"word_count" => words, "literal_equal" => literal_equal?(hits),
         "excess_words" => words * (hits.size - 1), "report" => @name, "unit" => unit, "ngram" => width, "normalized" => key,
         "count" => hits.size, "total" => total, "relative" => ((hits.size * 1_000_000 + total / 2) / total) / 1e6,
         "document_count" => documents.uniq { |doc| doc["path"] }.size, "documents" => documents,
         "originals" => originals, "locations" => locations}
      end
    end
  end
end
