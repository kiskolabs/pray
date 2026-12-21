# frozen_string_literal: true

def analysis_matrix(tool)
  fixture("compose-fragment") do |root, _, dest|
    command = ->(*args) { JSON.parse(run(tool, root, "analyze", "--json", *args)) }
    run(tool, root, "analyze", success: false, exit_code: 6)
    note = File.join(root, "packages/base/exports/note.md")
    File.write(note, "Ääni soi. Ääni soi!\n")
    FileUtils.cp_r(File.join(root, "packages/base"), File.join(root, "packages/side"))
    spec = File.join(root, "packages/side/base.prayspec")
    File.write(spec, File.read(spec).sub("sample/base", "sample/side").sub('"fragment"', '"file"'))
    File.write(File.join(root, "packages/side/exports/note.md"), "Ääni soi? Stop.")
    File.open(File.join(root, "Prayfile"), "a") { |f| f.puts 'pray "sample/side", path: "packages/side", file: "side.md"' }
    run(tool, root, "install")
    File.open(dest, "a") { |f| f.puts "Local." }
    File.write(File.join(root, "unrelated.md"), "ignored")
    before = File.binread(dest)
    config = File.join(root, "analysis.json")
    File.write(config, JSON.generate(window: 2, long_sentence: 2))
    options = ["--config", "analysis.json"]
    data = command.call(*options)
    analysis_parity(:workspace, data)
    raise "schema" unless data["schema"] == "pray.analysis/1" && data["scope"] == "workspace"
    report = data.fetch("reports").first
    docs = report.fetch("documents")
    total = report.fetch("total")
    raise "documents" unless docs.map { |d| d["path"] } == ["INSTRUCTIONS.md", "side.md"]
    raise "tokens #{total}" unless total["tokens"] == 8 && total["sentence_count"] == 5
    raise "frequency" unless total.dig("words", "top") == [["soi", 3], ["ääni", 3], ["local", 1], ["stop", 1]]
    raise "sentences" unless total.dig("sentences", "long") == 3 && total.dig("sentences", "p95") == 2
    raise "window" unless total.dig("diversity", "mattr") == 1 && total.dig("diversity", "ttr") == 0.5
    raise "phrases" unless total["phrases"] == [["ääni soi", 3]]
    raise "duplicates" unless total.dig("duplicates", 0, "count") == 3 && total.dig("duplicates", 0, "last") == [1, 1]
    raise "TF-IDF" unless docs.first["keywords"] == [["local", 0.081093]]
    ranked = JSON.parse(run(tool, root, "analyze", "--frequency"))
    analysis_parity(:applied_frequencies, ranked)
    raise "marker leak" unless ranked.select { |row| row["unit"] == "words" }.sum { |row| row["count"] } == 8
    raise "locked locations" unless ranked.first["documents"].map { |d| d["count"] } == [2, 1]
    raise "nondeterministic" unless command.call(*options) == data
    raise "changed output" unless before == File.binread(dest)
    summary = run(tool, root, "analyze", "--format", "text")
    raise "summary" unless summary.include?("8 tokens") && summary.include?("5 sentences")
    File.write(config, JSON.generate(modules: ["words"], top: 1, stop_words: ["soi"]))
    limited = command.call(*options).dig("reports", 0, "total")
    raise "selection" unless limited.dig("words", "top") == [["ääni", 3]] && !limited.key?("phrases")
    File.write(config, JSON.generate(redact: true, stop_words: ["ääni"]))
    raise "redaction" if command.call(*options).to_s.include?("ääni")
    [{"window" => 0}, {"top" => 1000}, {"modules" => ["missing"]}, {"unknown" => 1}, {"cases" => []}, {"modules" => %w[words words]}].each do |bad|
      File.write(config, JSON.generate(bad))
      run(tool, root, "analyze", *options, success: false, exit_code: 2)
    end
    File.binwrite(File.join(root, "side.md"), "\xff".b)
    raise "binary" unless command.call.dig("reports", 0, "skipped") == ["side.md"]
    File.rename(dest, "#{dest}.saved")
    File.symlink("#{dest}.saved", dest)
    run(tool, root, "analyze", success: false)
  end
  analysis_cases(tool)
end

def analysis_cases(tool)
  Dir.mktmpdir do |root|
    FileUtils.cp_r("fixtures/render/inputs/packages/base/.", root)
    arguments = ["analyze", "--prayspec", "base.prayspec"]
    raw = JSON.parse(run(tool, root, *arguments))
    raise "source" unless raw.dig("reports", 0, "name") == "source"
    path = File.join(root, "cases.json")
    binds = {name: "first", enabled: false, count: 2, items: [], tags: ["once"]}
    cases = [{name: "short", binds: binds}, {name: "long", binds: binds.merge(name: "two more words", level: "high")}]
    File.write(path, JSON.generate(cases: cases))
    arguments += ["--config", "cases.json"]
    result = JSON.parse(run(tool, root, *arguments))
    analysis_parity(:publisher, result)
    reports = result["reports"]
    raise "cases" unless reports.map { |r| r["name"] } == %w[short long]
    raise "expansion" unless reports.last["total"]["tokens"] == reports.first["total"]["tokens"] + 2
    raise "default" unless reports.first.dig("total", "words", "top").include?(["low", 1])
    rows = run(tool, root, *arguments, "--format", "jsonl").lines.map { |line| JSON.parse(line) }
    analysis_parity(:rendered_frequencies, rows)
    raise "case isolation" unless rows.select { |row| row["normalized"] == "more" }.map { |row| row["report"] } == ["long"]
    private_rows = JSON.parse(run(tool, root, *arguments, "--format", "counts"))
    expected = reports.map do |r|
      r["total"].slice("bytes", "tokens", "sentence_count").merge("documents" => r["documents"].size, "skipped" => r["skipped"].size)
    end
    raise "disclosed terms or metadata" unless private_rows == expected
    run(tool, root, *arguments, "--frequency", "--format", "counts", success: false, exit_code: 2)
    raise "wrote lock" if File.exist?(File.join(root, "Prayfile.lock"))
    cases.last[:exports] = ["absent"]
    File.write(path, JSON.generate(cases: cases))
    raise "partial output" unless run(tool, root, *arguments, success: false, exit_code: 2).empty?
    raise "partial CSV" unless run(tool, root, *arguments, "--format", "csv", success: false, exit_code: 2).empty?
    cases.last[:exports] = ["note"]
    binds[:enabled] = "false"
    File.write(path, JSON.generate(cases: cases))
    run(tool, root, *arguments, success: false, exit_code: 5)
    run(tool, root, "analyze", "--prayspec", "../base.prayspec", success: false)
  end
end

ANALYSIS_REPORTS = {}
def analysis_parity(key, value)
  reference = ANALYSIS_REPORTS[key] ||= value
  raise "inconsistent #{key} report" unless reference == value
end

def analysis_edge(tool)
  fixture("compose-fragment") do |root, lock, _|
    run(tool, root, "install")
    [lock, File.join(root, "Prayfile")].each do |control|
      File.rename(control, "#{control}.saved")
      File.symlink("#{control}.saved", control)
      run(tool, root, "analyze", success: false)
      File.rename("#{control}.saved", control)
    end
  end
  Dir.mktmpdir do |root|
    FileUtils.cp_r("fixtures/render/compose-fragment/packages/base/.", root)
    File.write(File.join(root, "exports/note.md"), (1..20).map { |i| "a" * 2048 + i.to_s }.join(" "))
    raw = run(tool, root, "analyze", "--prayspec", "base.prayspec")
    raise "incomplete JSON after #{raw.bytesize} bytes" unless raw.end_with?("}\n")
    raise "large ranking" unless JSON.parse(raw).dig("reports", 0, "total", "words", "unique") == 20
  end
  Dir.mktmpdir do |root|
    FileUtils.cp_r("fixtures/render/inputs/packages/base/.", root)
    spec = File.join(root, "base.prayspec")
    large = File.read(spec).sub('join: ", "', "join: #{("a" * 8192).to_json}")
    File.write(spec, large.sub('type: "Tags"', "type: \"Tags\", default: #{Array.new(1026, "x").to_json}"))
    run(tool, root, "analyze", "--prayspec", "base.prayspec", success: false, exit_code: 5)
    FileUtils.cp("fixtures/render/compose-fragment/packages/base/base.prayspec", spec)
    FileUtils.mkdir_p(File.join(root, "exports"))
    File.write(File.join(root, "exports/note.md"), "a " * 250_001)
    run(tool, root, "analyze", "--prayspec", "base.prayspec", success: false, exit_code: 5)
  end
  fixture("provisioned") do |root, lock, dest|
    run(tool, root, "install")
    File.open(File.join(root, "Prayfile"), "a") do |file|
      file.puts 'tree "other" do', '  pray "sample/other", path: "other-package"', 'end'
    end
    FileUtils.mkdir_p(File.join(root, "other"))
    File.rename(dest, File.join(root, "other/leaf"))
    File.write(lock, File.read(lock).gsub("INSTRUCTIONS.md", "other/leaf"))
    run(tool, root, "analyze", success: false, exit_code: 6)
  end
end
