# frozen_string_literal: true

module Pray
  module Analysis
    class Metrics
      attr_reader :words, :tokens

      def initialize(options)
        @options = options
        @modules = options["modules"]
        @stop = options["stop_words"].to_set
        @tokens = @bytes = @windows = 0
        @distinct_by_width = Hash.new(0)
        @words = Hash.new(0)
        @starts = Hash.new(0)
        @phrases = Hash.new(0)
        @repeats = {}
        @lengths = []
      end

      def add(parts, index, bytes)
        @bytes += bytes
        parts.each do |line, tokens|
          @tokens += tokens.size
          @lengths << tokens.size
          tokens.each { |key| @words[key] += 1 } if @modules.intersect?(%w[words diversity keywords])
          @starts[tokens.first] += 1 if enabled?("sentences") && !@options["redact"]
          if enabled?("phrases") && !@options["redact"]
            tokens.each_cons(@options["ngram"]) { |group| @phrases[group.join(" ")] += 1 }
          end
          next unless enabled?("duplicates")

          location = [index, line]
          row = @repeats[tokens.join(" ")] ||= {"count" => 0, "first" => location}
          row["count"] += 1
          row["last"] = location
        end
        windows(parts.flat_map(&:last)) if enabled?("diversity")
      end

      def output
        result = {"bytes" => @bytes, "tokens" => tokens, "sentence_count" => @lengths.size}
        result["words"] = {"unique" => words.size, "top" => rank(words, filter: true)} if enabled?("words")
        result["phrases"] = rank(@phrases, minimum: 2) if enabled?("phrases")
        result["sentences"] = sentences if enabled?("sentences")
        result["diversity"] = diversity if enabled?("diversity")
        if enabled?("duplicates")
          rows = @repeats.select { |_, row| row["count"] > 1 }
          result["duplicates"] = rows.sort_by { |key, row| [-row["count"], key] }.first(@options["top"]).map(&:last)
        end
        result
      end

      def keywords(frequencies, count)
        return [] if @options["redact"]

        weights = words.filter_map do |term, frequency|
          reach = frequencies[term]
          next if reach == count || @stop.include?(term)

          [term, (frequency.fdiv(tokens) * Math.log((count + 1).fdiv(reach + 1))).round(6)]
        end
        weights.sort_by { |term, weight| [-weight, term] }.first(@options["top"])
      end

      private

      def enabled?(name)
        @modules.include?(name)
      end

      def rank(counts, minimum: 1, filter: false)
        return [] if @options["redact"]

        rows = counts.select { |word, n| n >= minimum && !(filter && @stop.include?(word)) }
        rows.sort_by { |key, n| [-n, key] }.first(@options["top"])
      end

      def windows(words)
        size = [@options["window"], words.length].min
        seen = Hash.new(0)
        words.each_with_index do |word, i|
          seen[word] += 1
          if i >= size
            old = words[i - size]
            seen.delete(old) if (seen[old] -= 1).zero?
          end
          next if i + 1 < size

          @windows += 1
          @distinct_by_width[size] += seen.size
        end
      end

      def sentences
        sorted = @lengths.sort
        {"mean" => tokens.fdiv([sorted.size, 1].max).round(6), "max" => sorted.last || 0,
         "p95" => sorted[(sorted.size * 95 + 99) / 100 - 1] || 0,
         "long" => sorted.count { |n| n >= @options["long_sentence"] }, "starters" => rank(@starts)}
      end

      def diversity
        entropy = words.values.sum do |count|
          p = count.fdiv(tokens)
          -p * Math.log2(p)
        end
        {"ttr" => words.size.fdiv([tokens, 1].max).round(6), "hapax" => words.values.count(1),
         "entropy" => (entropy / Math.log2([words.size, 2].max)).round(6),
         "mattr" => (@distinct_by_width.sum { |k, n| Rational(n, k) } / [@windows, 1].max).round(6).to_f}
      end
    end
  end
end
