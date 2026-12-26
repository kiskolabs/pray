# frozen_string_literal: true

# Test end-to-end consistency separately from the solver. Report optional
# evidence and unbound prayspec fields without treating them as authenticated.
require "digest"
require_relative "clients"

def mutations(lock, bytes)
  id = lock.match(/^id = "(\w+)"/)[1]
  input = lock.match(/^source_checksum = "(.*?)"/)[1]
  digest = "sha256:#{Digest::SHA256.hexdigest(bytes)}"
  wrong = "sha256:#{"0" * 64}"
  record = <<~TOML

    [[verification_record]]
    kind = "render_output"
    subject = "INSTRUCTIONS.md##{id}"
    subject_hash = "#{digest}"
    verifier = "pray 2.0.0"
    method = "hash"
    policy = "render-managed"
    input_hash = "#{input}"
    observed_hash = "#{wrong}"
    observed_at = "2026-06-29T14:07:56Z"
    provenance = "final injected bytes"
  TOML
  package = lock.match(/^\[\[package\]\].*?(?=^\[\[target\]\])/m)[0]
  differing = package.sub('version = "1.0.0"', 'version = "1.0.1"')
  raise "missing package version" if differing == package

  {
    control: lock,
    observed: lock + record,
    digest: %(render_digest = "#{wrong}"\n) + lock,
    annotations: lock.sub("[[package]]", "[[package]]\nannotation_provenance = \"unverified\""),
    identical: lock.sub(package, package + package),
    duplicate_first: lock.sub(package, differing + package),
    duplicate_last: lock.sub(package, package + differing),
    export: lock.sub(/^export = "note"$/, 'export = "other"'),
    owner: lock.sub(/^package = "sample\/base"$/, 'package = "sample/other"'),
    source: lock.sub(/^source_checksum = ".*"$/, %(source_checksum = "#{wrong}")),
    missing_silenced: lock.sub(/^silenced = false\n/, ""),
    wrong_artifact: lock.sub(/^artifact_hash = ".*"$/, %(artifact_hash = "#{wrong}"))
  }
end

def inspect_lock(tool, root)
  lock = "#{root}/Prayfile.lock"
  dest = "#{root}/INSTRUCTIONS.md"
  raise "cannot install" unless invoke(tool, root, "install", "--offline").first.zero?
  original = File.binread(lock)
  bytes = File.binread(dest)
  failures = []
  mutations(original, bytes).each do |name, changed|
    raise "mutation absent" if name != :control && changed == original

    File.binwrite(lock, changed)
    codes = [%w[verify --strict], %w[install --frozen --offline]].map do |args|
      code = invoke(tool, root, *args).first
      raise "read-only check mutated files" unless File.binread(lock) == changed && File.binread(dest) == bytes

      code
    end
    puts "#{tool} #{name} verify=#{codes.first} frozen=#{codes.last}"
    case name
    when :control
      failures << name unless codes.all?(&:zero?)
    when :observed, :digest, :annotations
      failures << name unless codes == [8, 8]
    when :duplicate_first, :duplicate_last, :identical, :missing_silenced
      failures << name unless codes == [2, 2]
    else
      failures << name unless codes.first == 6 && !codes.last.zero?
    end
  end
  File.binwrite(lock, original)
  spec = "#{root}/packages/base/base.prayspec"
  File.write(spec, File.read(spec).sub("  spec.files", "  spec.license = \"MIT\"\n  spec.files"))
  verify = invoke(tool, root, "verify", "--strict").first
  code, report = invoke(tool, root, "license")
  puts "#{tool} spec-only verify=#{verify} inspection=#{code} shows-new-id=#{report.include?("MIT")}"
  failures << :spec_only unless verify.zero? && code.zero? && report.include?("MIT")
  failures
end

def inspect_catalog(tool, root, name)
  FileUtils.cp_r("prayers/prayer-publisher", "#{root}/base")
  spec = Dir["#{root}/base/*.prayspec"].fetch(0)
  File.write(spec, File.read(spec).sub(/spec\.name = "[^"]+"/, "spec.name = #{name.dump}"))
  File.write("#{root}/Prayfile", "prayfile \"1\"\npray #{name.dump}, path: \"base\"\n")
  catalog = "#{root}/catalog"
  publish = invoke(tool, root, "publish", "--strict", "--root", catalog).first
  search, out = invoke(tool, root, "search", "prayer-publisher", "--root", catalog)
  visible = search.zero? && out.include?(name)
  puts "#{tool} #{name} publish=#{publish} search=#{search} visible=#{visible}"
  return publish.zero? && visible if name.include?("/")

  !publish.zero? && Dir.glob("#{catalog}/**/*").none? { |path| File.file?(path) }
end

failures = []
TOOLS.each_key do |tool|
  Dir.mktmpdir do |root|
    FileUtils.cp_r("fixtures/resolver/path-package/.", root)
    inspect_lock(tool, root).each { |key| failures << "#{tool} #{key}" }
  end
  %w[sample/prayer-publisher prayer-publisher].each do |name|
    Dir.mktmpdir { |root| failures << "#{tool} #{name}" unless inspect_catalog(tool, root, name) }
  end
end
abort "Counterexamples: #{failures.join(", ")}" unless failures.empty?
