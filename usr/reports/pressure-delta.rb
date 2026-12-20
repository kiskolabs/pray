# frozen_string_literal: true

require_relative "../../scripts/lib/pressure_bench"

abort "usage: ruby usr/reports/pressure-delta.rb BEFORE.json AFTER.json" unless ARGV.length == 2
begin
  reports = ARGV.map { |path| JSON.parse(File.read(path)) }
  puts JSON.pretty_generate(PressureBench.compare(*reports))
rescue ArgumentError, KeyError, JSON::ParserError, SystemCallError => error
  abort error.message
end
