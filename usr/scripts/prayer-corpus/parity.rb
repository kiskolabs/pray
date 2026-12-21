# frozen_string_literal: true

require "tmpdir"
require "json"
require "open3"

def read_fixture(name)
  JSON.parse(File.read("testdata/shared/analysis/multilingual/#{name}.json"))
end

texts = read_fixture("boundaries").values.flatten(1).map { |lines| lines.join.delete("[]") }
texts.concat(read_fixture("pairs").values.flatten)
texts.concat(read_fixture("challenge").values.flatten(1).flat_map { |row| row.drop(1) })

Dir.mktmpdir do |root|
  Dir.mkdir("#{root}/docs")
  files = texts.each_with_index.map do |body, i|
    name = "docs/#{i}.md"
    File.write("#{root}/#{name}", body)
    name
  end
  File.write("#{root}/study.prayspec", <<~SPEC)
    Package::Specification.new do |spec|
      spec.name = "sample/study"
      spec.version = "1.0.0"
      spec.files = #{JSON.generate(files)}
      spec.exports = {"docs" => { type: "folder", path: "docs" }}
    end
  SPEC
  File.write("#{root}/numbers.json", JSON.generate(numbers: true))
  tools = [%w[target/release/pray], %w[ruby rubygems/pray-cli/bin/pray], %w[node npmjs/pray-cli/bin/pray.js]]
  [[], %w[--config numbers.json]].each do |flags|
    reports = tools.map do |tool|
      raw, status = Open3.capture2(*tool, "--path", root, "analyze", "--prayspec", "study.prayspec", *flags)
      abort "analyze failed" unless status.success?
      data = JSON.parse(raw)
      abort "missing document" unless data.dig("reports", 0, "documents").size == texts.size
      data
    end
    abort "different reports" unless reports[0] == reports[1] && reports[1] == reports[2]
    counts = reports.first.dig("reports", 0, "total").slice("bytes", "tokens", "sentence_count")
    rankings = tools.map do |tool|
      raw, status = Open3.capture2(*tool, "--path", root, "analyze", "--prayspec", "study.prayspec", "--frequency", *flags)
      abort "export failed" unless status.success?
      JSON.parse(raw)
    end
    abort "different frequencies" unless rankings.uniq.size == 1
    rows = rankings.first
    %w[words sentences].zip(%w[tokens sentence_count]) do |unit, field|
      hits = rows.select { |row| row.fetch("unit") == unit }.sum { |row| row.fetch("locations").size }
      abort "lost #{unit} locations" unless hits == counts.fetch(field)
    end
    puts JSON.generate(counts.merge(documents: texts.size, numbers: !flags.empty?, frequency_rows: rows.size))
  end
end
