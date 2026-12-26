# frozen_string_literal: true

require "json"
require "securerandom"
require_relative "clients"

def check(tool, root, *args, refused: nil)
  home = File.join(root, "home")
  FileUtils.mkdir_p(home)
  snapshot = -> { %w[Prayfile.lock INSTRUCTIONS.md].map { |file|
    path = File.join(root, file)
    File.binread(path) if File.file?(path)
  } }
  before = snapshot.call
  code, out, error = invoke(tool, root, *args, home: home)
  if refused
    raise "#{tool} #{args} expected #{refused}, got #{code} #{error}" unless code.between?(3, 6) && refused.match?(error)
    raise "refusal changed project" unless before == snapshot.call
  elsif !code.zero?
    raise "#{tool} #{args} failed #{code} #{error}"
  end
  out
end

def policy(root, text)
  FileUtils.mkdir_p("#{root}/home")
  File.write("#{root}/home/trust.toml", "[default]\n#{text}\n")
end

def unsigned(tool, base)
  {"allow = false" => /blocked|denied/i, "require_signed_packages = true" => /sign/i,
   'allowed_publishers = ["SHA256:ABCD"]' => /publisher|sign/i}.each do |rule, diagnostic|
    root = Dir.mktmpdir("unsigned", base)
    FileUtils.cp_r("fixtures/resolver/registry-distribution/.", root)
    policy(root, rule)
    check(tool, root, "install", "--strict", refused: diagnostic)
    policy(root, "")
    check(tool, root, "install", "--strict")
    check(tool, root, "vendor")
    policy(root, rule)
    check(tool, root, "verify", "--strict", refused: diagnostic)
    check(tool, root, "install", "--offline", "--frozen", refused: diagnostic)
  end
  puts "#{tool} unsigned controls passed"
end

def signed(tool, base)
  root = Dir.mktmpdir("signed", base)
  FileUtils.cp_r("fixtures/resolver/path-package/.", root)
  key = "#{base}/seed"
  File.binwrite(key, SecureRandom.random_bytes(32))
  spec = "#{root}/packages/base/base.prayspec"
  File.write(spec, File.read(spec).sub("  spec.files", "  spec.license = \"MIT\"\n  spec.authors = [\"Fixture\"]\n  spec.files"))
  FileUtils.cp("LICENSE.md", "#{root}/packages/base/LICENSE")
  File.write(spec, File.read(spec).sub('["exports/', '["LICENSE", "exports/'))
  dist = "#{root}/distribution"
  check("rust", root, "publish", "--root", dist, "--signing-key", key)
  manifest = File.read("fixtures/resolver/registry-distribution/Prayfile").sub(', source: "dist"', "")
  File.write("#{root}/Prayfile", manifest)
  file = "#{dist}/v1/packages/sample/base.json"
  metadata = JSON.parse(File.read(file))
  record = metadata.fetch("versions").first
  fingerprint = record.fetch("signer_fingerprint")
  policy(root, "require_signed_packages = true\nallowed_publishers = [#{fingerprint.dump}]")
  check(tool, root, "install", "--strict")
  check(tool, root, "verify", "--strict")
  check(tool, root, "install", "--offline", "--frozen")
  raise "missing signing identity" unless File.read("#{root}/Prayfile.lock").include?(fingerprint)
  handoff(tool, base, root, fingerprint)
  policy(root, 'allowed_publishers = ["SHA256:ABCD"]')
  check(tool, root, "verify", "--strict", refused: /publisher|trusted|fingerprint/i)
  policy(root, "allowed_publishers = [#{fingerprint.dump}]")
  record["signature"] = "sha256:" + ("a" * 64)
  File.write(file, JSON.generate(metadata))
  check(tool, root, "install", "--offline", "--frozen", refused: /sign|publisher|trusted/i)
  puts "#{tool} publisher controls passed"
end

def transfer(writer, base)
  original = Dir.mktmpdir("origin", base)
  FileUtils.cp_r("fixtures/resolver/registry-distribution/.", original)
  check(writer, original, "install")
  handoff(writer, base, original)
end

def handoff(writer, base, original, fingerprint = nil)
  approved = File.binread("#{original}/Prayfile.lock")
  check(writer, original, "vendor")
  TOOLS.each_key do |reader|
    copy = Dir.mktmpdir("detached", base)
    FileUtils.mkdir_p("#{copy}/.pray")
    %w[Prayfile Prayfile.lock INSTRUCTIONS.md].each { |item| FileUtils.cp("#{original}/#{item}", copy) }
    FileUtils.cp_r("#{original}/.pray/vendor", "#{copy}/.pray")
    policy(copy, fingerprint ? 'allowed_publishers = ["SHA256:ABCD"]' : "require_signed_packages = true")
    check(reader, copy, "install", "--offline", "--frozen", refused: /sign|publisher|trusted/i)
    policy(copy, fingerprint ? "allowed_publishers = [#{fingerprint.dump}]" : "")
    archive = Dir["#{copy}/.pray/vendor/*/*/.pray-*.praypkg"].fetch(0)
    bytes = File.binread(archive)
    File.binwrite(archive, bytes + "changed")
    check(reader, copy, "install", "--offline", "--frozen", refused: /snapshot/i)
    File.binwrite(archive, bytes)
    check(reader, copy, "install", "--offline", "--frozen")
    check(reader, copy, "verify", "--strict")
    raise "license identity" unless check(reader, copy, "license").include?("sample/base")
    raise "changed selection" unless approved == File.binread("#{copy}/Prayfile.lock")
    puts "#{writer} -> #{reader} #{fingerprint ? "signed" : "unsigned"} detached transfer passed"
  end
end

failures = []
TOOLS.each_key do |tool|
  %i[unsigned signed transfer].each do |test|
    Dir.mktmpdir { |base| send(test, tool, base) }
  rescue RuntimeError, KeyError => e
    failures << "#{tool} #{test}: #{e.message}"
  end
end
abort failures.join("\n") unless failures.empty?
