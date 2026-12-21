# frozen_string_literal: true

def frequency_matrix(tool)
  Dir.mktmpdir do |root|
    FileUtils.cp_r("testdata/shared/analysis/.", root)
    File.write(File.join(root, "docs/prose"), "🐈 Run,\"Fast\" now! RUN fast now.\r\nRun fast.")
    File.write(File.join(root, "docs/terms"), "run, fast.\nOnly once.")
    args = ["analyze", "--prayspec", "sample.prayspec", "--config", "config.json"]
    config = ->(frequency, **rest) { File.write(File.join(root, "config.json"), JSON.generate(rest.merge(frequency: frequency))) }
    config.call({ngrams: [2, 3]})
    rows = JSON.parse(run(tool, root, *args))
    analysis_parity(:frequencies, rows)
    first = rows.first
    raise "word frequency" unless first.values_at("unit", "normalized", "count", "total", "relative") == ["words", "fast", 4, 12, 0.333333]
    raise "document counts" unless first["document_count"] == 2 && first["documents"].map { |d| d["count"] } == [3, 1]
    raise "columns" unless first["locations"] == [[0, 1, 8, 0], [0, 1, 23, 1], [0, 2, 5, 1], [1, 1, 6, 1]]
    raise "variants" unless first["originals"] == [["Fast", 1], ["fast", 3]]
    phrases = rows.select { |r| r["unit"] == "phrases" }
    raise "windows" unless phrases.map { |r| r.values_at("ngram", "total") }.uniq == [[2, 7], [3, 2]]
    raise "raw phrase" unless phrases.first["originals"].first == ['Run,"Fast', 1]
    sentences = rows.select { |r| r["unit"] == "sentences" }
    raise "sentence" unless sentences.map { |r| r["count"] } == [2, 2, 1]
    raise "raw sentence" unless sentences[1]["originals"].first == ['🐈 Run,"Fast" now!', 1]
    raise "length or literal equality" unless sentences[1].values_at("word_count", "literal_equal", "excess_words") == [3, false, 3]
    lines = run(tool, root, *args, "--format", "jsonl").each_line.map { |line| JSON.parse(line) }
    raise "JSONL" unless lines == rows
    csv = run(tool, root, *args, "--format", "csv")
    verify_frequency_csv(csv, rows)
    config.call({units: ["words"], limit: 1, min_count: 2, max_count: 3, locations: false, originals: false})
    selected = JSON.parse(run(tool, root, *args, "--frequency"))
    raise "filtered" unless selected.size == 1 && selected.first.values_at("normalized", "relative", "locations", "originals") == ["now", 0.166667, [], []]
    config.call({units: ["sentences"], originals: false})
    linked = JSON.parse(run(tool, root, *args))
    raise "dangling variant" unless linked.first["locations"].first.last.nil?
    config.call({min_count: 20})
    raise "empty" unless run(tool, root, *args, "--format", "jsonl").empty?
    config.call({}, redact: true)
    run(tool, root, *args, success: false, exit_code: 2)
    [{limit: 0}, {min_count: 3, max_count: 2}, {ngrams: []}, {ngrams: [2, 2]}, {ngrams: [6]},
      {units: ["missing"]}, {originals: 1}, {other: true}, nil].each do |bad|
      config.call(bad)
      run(tool, root, *args, success: false, exit_code: 2)
    end
    config.call({limit: nil, units: ["words"]}, stop_words: ["run"])
    File.write(File.join(root, "docs/terms"), (1..150).map { |i| "word#{i}" }.join(" "))
    many = JSON.parse(run(tool, root, *args))
    raise "unlimited" unless many.length == 152 && many.none? { |r| r["normalized"] == "run" }
    config.call({units: ["sentences"]})
    File.write(File.join(root, "docs/prose"), "\0Start here\0\n")
    row = JSON.parse(run(tool, root, *args)).find { |entry| entry["normalized"] == "start here" }
    raise "lost embedded control" unless row["originals"] == [["\0Start here\0", 1]]
    check_sentence_ranking(tool, root, config, args)
    config.call({})
    File.binwrite(File.join(root, "docs/terms"), "\xff".b)
    raise "partial export" unless run(tool, root, *args, success: false, exit_code: 5).empty?
  end
end

def verify_frequency_csv(csv, rows)
  header, *data = csv.lines(chomp: true)
  fields = %w[report unit ngram normalized count total relative document_count documents originals locations word_count literal_equal excess_words]
  raise "header" unless header == fields.join(",")
  raise "CSV length" unless data.size == rows.size
  data.zip(rows) do |line, row|
    cells = line.scan(/"((?:[^"]|"")*)"|([^,"]+)/).map { |quoted, raw| quoted ? quoted.gsub('""', '"') : raw }
    raise "CSV fields" unless cells.size == fields.size
    fields.zip(cells) do |key, value|
      decoded = %w[report unit normalized].include?(key) ? value : JSON.parse(value)
      raise "CSV #{key}" unless decoded == row.fetch(key)
    end
  end
end

def check_sentence_ranking(tool, root, config, args)
  File.write(File.join(root, "docs/prose"), "Stop. Stop. Stop. Stop. Keep files local. Keep files local. Check every private file. Check every private file.")
  File.write(File.join(root, "docs/terms"), "Check every private file!")
  read = ->(**opts) do
    config.call({units: ["sentences"], limit: 1, originals: false}.merge(opts))
    JSON.parse(run(tool, root, *args)).first
  end
  raise "short rules" unless read.call["normalized"] == "stop"
  ranked = read.call(order: "excess_words")
  raise "length ranking" unless ranked.values_at("word_count", "excess_words", "literal_equal", "total") == [4, 8, false, 9]
  raise "all locations" unless ranked["locations"].length == 3 && ranked["originals"].empty?
  raise "pre-filter" unless read.call(min_words: 2, max_count: 2)["literal_equal"]
  raise "length before limit" unless read.call(min_words: 4) == ranked
  [{min_words: 0}, {order: "unknown"}].each do |bad|
    config.call(bad)
    run(tool, root, *args, success: false, exit_code: 2)
  end
end
