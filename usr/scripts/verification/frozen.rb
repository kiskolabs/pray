# frozen_string_literal: true

require_relative "clients"

FILES = %w[Prayfile Prayfile.lock INSTRUCTIONS.md packages/base/exports/note.md].freeze

def snapshot(root)
  FILES.map { |name| File.binread(File.join(root, name)) if File.exist?(File.join(root, name)) }
end

def variants(lock)
  other = lock.sub(/^generated_by = .*$/, 'generated_by = "pray 1.27.0"')
  changed = lock.sub(/^artifact_hash = .*$/, %(artifact_hash = "sha256:#{"0" * 64}"))
  states = {original: lock, producer: other, incomplete: other.sub(/^source = \[\]\n/, ""),
    empty_producer: lock.sub(/^generated_by = .*$/, 'generated_by = ""'), stale: changed, absent: nil}
  raise "fixture no longer discriminates lock states" unless states.values.uniq.size == states.size

  states
end

failures = []
TOOLS.each_key do |writer|
  Dir.mktmpdir do |base|
    fixture = "#{base}/original"
    FileUtils.cp_r("fixtures/resolver/path-package", fixture)
    raise "#{writer} cannot seed" unless invoke(writer, fixture, "install", "--offline").first.zero?

    _, lock, target, source = snapshot(fixture)
    destinations = {matching: target, absent: nil, edited: target.sub("resolver fixture", "Local edit")}
    raise "unexpected fixture" if destinations.values.uniq.size != 3 || source.nil?

    locks = variants(lock)
    states = locks.keys.product(destinations.keys, [true, false])
    TOOLS.each_key do |reader|
      states.each_with_index do |(key, dest, current), i|
        root = "#{base}/#{reader}-#{i}"
        FileUtils.cp_r(fixture, root)
        [locks[key], destinations[dest], current ? source : source + "Changed\n"].each_with_index do |bytes, j|
          path = "#{root}/#{FILES[j + 1]}"
          bytes ? File.binwrite(path, bytes) : File.unlink(path)
        end
        before = snapshot(root)
        expected = %i[original producer].include?(key) && dest == :matching && current
        code = invoke(reader, root, "install", "--frozen", "--offline").first
        unchanged = snapshot(root) == before
        next if code.zero? == expected && unchanged

        failures << "#{writer} -> #{reader} #{key} #{dest} current=#{current} exit=#{code} unchanged=#{unchanged}"
      end
      puts "#{writer} -> #{reader}: #{states.size} frozen transitions"
    end
  end
end
abort failures.join("\n") unless failures.empty?
