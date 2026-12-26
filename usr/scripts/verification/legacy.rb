# frozen_string_literal: true

require_relative "clients"

# Captured by running Ruby pray 1.27.0 install --offline on path-package.
def migration(tool, root)
  FileUtils.cp_r("fixtures/resolver/path-package/.", root)
  FileUtils.cp_r("#{__dir__}/legacy/.", root)
  lock = "#{root}/Prayfile.lock"
  output = "#{root}/INSTRUCTIONS.md"
  recipe = "#{root}/Prayfile"
  original, body, manifest = [lock, output, recipe].map { |file| File.binread(file) }
  state = -> { [File.binread(lock), File.binread(output)] }
  install = %w[install --offline]
  [%w[install --locked --offline], %w[install --frozen --offline], %w[plan], %w[verify], %w[apply]].each do |args|
    code, _, err = invoke(tool, root, *args)
    raise "#{tool} #{args} #{code} #{err}" unless code == 2 && state.call == [original, body]
  end
  [
    [original.sub("1.27.0", "1.27.1"), body, manifest],
    [original.sub("1.0.0", "1.0.1"), body, manifest],
    [original.sub("path:", "registry:"), body, manifest],
    [original.sub(/\[\[target\]\].*?\n\n/m, ""), body, manifest],
    [original, body.sub("resolver fixture", "manual edit"), manifest],
    [original, body, manifest.sub("compose", "source \"dist\", \"distribution\"\ncompose")],
    [original + "[[broken", body, manifest]
  ].each_with_index do |(bytes, content, text), index|
    File.binwrite(lock, bytes)
    File.binwrite(output, content)
    File.binwrite(recipe, text)
    code = invoke(tool, root, *install).first
    raise "#{tool} unsafe repair #{index}" if code.zero? || state.call != [bytes, content]
  end
  stale = original.sub(/^manifest_hash = .*/, 'manifest_hash = "old"')
  File.binwrite(lock, "source = []\n" + stale)
  code, _, err = invoke(tool, root, "verify")
  raise "#{tool} misleading manifest diagnostic #{code} #{err}" unless code == 6 && err.include?("manifest hash")

  File.binwrite(lock, stale)
  code, _, err = invoke(tool, root, *install)
  return "#{tool} install #{code} #{err}" unless code.zero?

  repaired, result = state.call
  raise "#{tool} ownership or pin" unless result == body && repaired.include?('version = "1.0.0"') && repaired.match?(/^source = \[\]$/)

  [%w[plan], %w[verify --strict], %w[drift], %w[install --frozen --offline], install].each do |args|
    code, _, err = invoke(tool, root, *args)
    raise "#{tool} #{args} #{code} #{err}" unless code.zero? && state.call == [repaired, body]
  end
  puts "#{tool} legacy repair and replay passed"
  nil
end

failures = TOOLS.keys.filter_map { |tool| Dir.mktmpdir { |root| migration(tool, root) } }
abort failures.join("\n") unless failures.empty?
