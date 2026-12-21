# frozen_string_literal: true

require_relative "../../analysis/publisher"

module Pray
  module CLI
    def analyze_command(arguments)
      flags = analysis_flags(arguments)
      root = Invocation.project_root
      config = flags["--config"]
      format = flags.fetch("--format", "json")
      frequency = flags.key?("--frequency") || %w[csv jsonl].include?(format)
      options, cases = Analysis.settings(config && Analysis.read(root, config, 65_536), frequency: frequency)
      raise Error.usage("frequency export requires JSON, JSONL or CSV") if options["frequency"] && %w[text counts].include?(format)
      budget = Analysis::Budget.new
      result = if flags["--prayspec"]
        Analysis.publisher(root, flags["--prayspec"], options, cases, budget)
      else
        raise Error.usage("cases require --prayspec") unless cases.empty?
        Analysis.workspace(root, options, budget)
      end
      if options["frequency"]
        export_frequencies(result.fetch("reports"), format)
      elsif format == "counts"
        counts = result.fetch("reports").map do |report|
          report.fetch("total").slice("bytes", "tokens", "sentence_count").merge(
            "documents" => report["documents"].size, "skipped" => report["skipped"].size
          )
        end
        puts JSON.generate(counts)
      elsif format == "text"
        result.fetch("reports").each do |report|
          total = report.fetch("total")
          puts "#{report["name"]}  #{report["documents"].size} documents  #{total["tokens"]} tokens  " \
               "#{total["sentence_count"]} sentences  #{total["bytes"]} bytes  #{report["skipped"].size} skipped"
        end
      else
        options = options.except("stop_words") if options["redact"]
        puts JSON.generate(result.merge("schema" => "pray.analysis/1", "settings" => options))
      end
    end

    FREQUENCY_FIELDS = %w[report unit ngram normalized count total relative document_count documents originals locations word_count literal_equal excess_words].freeze

    def export_frequencies(reports, format)
      puts FREQUENCY_FIELDS.join(",") if format == "csv"
      print "[" if format == "json"
      first = true
      reports.each do |report|
        report.each do |row|
          case format
          when "csv"
            puts frequency_csv(row)
          when "jsonl"
            puts JSON.generate(row)
          else
            print "," unless first
            print JSON.generate(row)
          end
          first = false
        end
      end
      puts "]" if format == "json"
    end

    def frequency_csv(row)
      FREQUENCY_FIELDS.map do |field|
        value = row.fetch(field)
        next value.to_s if value.is_a?(Numeric)
        text = value.is_a?(String) ? value : JSON.generate(value)
        text = "'#{text}" if field == "report" && text.start_with?("-")
        %("#{text.gsub('"', '""')}")
      end.join(",")
    end

    def analysis_flags(args)
      flags = {}
      usage = "pray analyze [--prayspec FILE] [--config FILE] [--frequency] [--json | --format json|text|counts|jsonl|csv]"
      while (key = args.shift)
        if key == "--frequency" && !flags.key?(key)
          flags[key] = true
          next
        end
        value = (key == "--json") ? "json" : args.shift
        key = "--format" if key == "--json"
        unless %w[--prayspec --config --format].include?(key) && !flags.key?(key) && value && !value.start_with?("--")
          raise Error.usage(usage)
        end
        flags[key] = value
      end
      raise Error.usage(usage) unless %w[json text counts csv jsonl].include?(flags.fetch("--format", "json"))
      flags
    end
  end
end
