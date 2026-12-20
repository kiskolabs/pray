# frozen_string_literal: true

require_relative "locked-span"
require_relative "../../rubygems/pray-cli/lib/pray/update_diff"

module DestinationPlan
  module_function

  def read(root, target)
    path = Pray::Verify.checked_destination(root, target)
    return if Pray::RenderDest.destination_kind(path) == :missing

    Pray::RenderDest.read_regular_bytes(path, target)
  end

  def change(path, before, after, diff)
    action = if before == after
      "unchanged"
    elsif before.nil?
      "create"
    elsif after.nil?
      "delete"
    else
      "update"
    end
    row = {path: path, action: action, before: before && Digest::SHA256.hexdigest(before),
      after: after && Digest::SHA256.hexdigest(after)}
    if diff && before != after
      row[:diff] = Pray::UpdateDiff.file_diff(path, action, before, after, Pray::UpdateDiff::LIMIT)
      row[:omitted] = true unless row[:diff]
    end
    row
  end

  def preview(root, diff)
    project = Pray.resolve_project(File.join(root, "Prayfile"), offline: true)
    previous = project.previous_lockfile
    targets = Pray.render_project(project)
    rows = targets.map do |target|
      before = read(root, target.path)
      retired = Pray::RenderReconcile.retired_span_checksums(previous, target)
      existing = Pray::RenderDest.decode_utf8(before || "", target.path)
      after = Pray::RenderReconcile.checked_content(existing, target.content, retired, target.path, previous)
      spans = target.managed_spans.map { |span| {package: span.package, export: span.export, marker: span.id} }
      change(target.path, before, after.b, diff).merge(spans: spans)
    end
    prior = Pray::RenderDest.previous_map(previous)
    Pray::RenderDest.validate_destinations!(project, previous).each do |file, _|
      after = Pray::Render.expected_provisioned_bytes(file.source, project.manifest.symbols || {}, file.bytes)
      rows << change(file.path, read(root, file.path), after.b, diff).merge(package: file.package, export: file.export)
      prior.delete(file.path)
    end
    prior.each_value do |record|
      before = read(root, record.path)
      next unless before

      kept = Pray::Hashing.sha256_prefixed(before) != record.content_hash
      rows << change(record.path, before, kept ? before : nil, diff).merge(retained_edit: kept)
    end
    packages = project.packages.map do |package|
      {name: package.declaration.name, version: package.spec.recorded_version, tree_hash: package.tree_hash}
    end
    {packages: packages.sort_by { |row| row[:name] }, destinations: rows.sort_by { |row| row[:path] }, findings: []}
  end
end

begin
  diff = ARGV.delete("--diff")
  raise ArgumentError unless ARGV.one?

  report = DestinationPlan.preview(File.realpath(ARGV.first), diff)
rescue Pray::Error => error
  report = {findings: [error.category]}
rescue SystemCallError, ArgumentError, TypeError, KeyError
  report = {findings: ["invalid_input"]}
end
puts JSON.generate(report.merge(scope: "destinations"))
exit 1 unless report[:findings].empty?
