# frozen_string_literal: true

ENV["BUNDLE_GEMFILE"] = File.expand_path("../../rubygems/pray-cli/Gemfile", __dir__)
require "bundler/setup"
require "json"
require_relative "../../rubygems/pray-cli/lib/pray"

module LockedSpan
  module_function

  def lookup(root, target, selector)
    path = File.join(root, "Prayfile.lock")
    data = Pray::RenderDest.read_regular_bytes(path, "Prayfile.lock")
    lock = Pray.parse_lockfile(Pray::RenderDest.decode_utf8(data, "Prayfile.lock"), complete: true)
    lock.managed_span.select! { |span| span.target == target }
    spans = lock.managed_span
    return unknown if spans.empty? || spans.uniq(&:id).length != spans.length
    return unknown unless spans.all? { |span| valid_span?(span) }

    markers = nil
    count = nil
    report = Pray::Verify.inspect_locked_destinations(root, lock) { |pairs, size| markers, count = pairs, size }
    findings = report.findings.map(&:kind).sort
    return unknown(findings) unless markers

    case selector
    when /\Acurrent:([1-9]\d*)\z/
      line = Regexp.last_match(1).to_i
      return unknown if line > count

      id, = markers.find { |_, (first, last)| line.between?(first, last) }
      return {ownership: "local", target: target, findings: []} if !id && findings.empty?
    when /\A(?:locked:)?([1-9]\d*)\z/
      line = Regexp.last_match(1).to_i
      matches = spans.select { |span| line.between?(span.open_line, span.close_line) }
      return unknown unless matches.one?

      id = matches.first.id
    else
      id = selector.delete_prefix("pray:")
    end
    span = spans.find { |entry| entry.id == id }
    return unknown(findings) unless span && markers[id]

    packages = lock.package.select { |entry| entry.name == span.package }
    return unknown unless span.local_embed? ? packages.empty? : packages.one?

    package = packages.first
    if package&.source
      sources = lock.source.select { |entry| entry.name == package.source }
      return unknown unless sources.one?

      source = sources.first
    end
    first, last, checksum = markers[id]
    {
      ownership: "managed", target: target, marker: id,
      current_lines: [first, last], locked_lines: [span.open_line, span.close_line],
      package: span.package, export: span.export, version: package&.version,
      source: package&.source, revision: source&.revision, tree_hash: package&.tree_hash,
      source_checksum: span.source_checksum, ideal_checksum: span.ideal_checksum,
      current_checksum: checksum, findings: findings
    }
  rescue Pray::Error, SystemCallError, ArgumentError, TypeError, KeyError
    unknown
  end

  def valid_span?(span)
    span.open_line.is_a?(Integer) && span.open_line.positive? &&
      span.close_line.is_a?(Integer) && span.close_line > span.open_line &&
      [span.source_checksum, span.ideal_checksum].all? { |value| value.is_a?(String) && value.match?(/\Asha256:[a-f0-9]{64}\z/) } &&
      [span.id, span.package, span.export].all? { |value| value.is_a?(String) && !value.empty? } &&
      [true, false].include?(span.silenced)
  end

  def unknown(findings = [])
    {ownership: "unknown", findings: findings.empty? ? ["verify_error"] : findings}
  end
end

if $PROGRAM_NAME == __FILE__
  result = ARGV.size == 3 ? LockedSpan.lookup(*ARGV) : LockedSpan.unknown
  puts JSON.generate(result.merge(source_check: "not_checked", scope: "destination"))
  exit 1 unless result[:findings].empty?
end
