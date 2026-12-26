# frozen_string_literal: true

# With one recognized span, disk may match the old body, the new body or neither.
def render_transitions(tool)
  %i[locked fresh divergent].product([false, true]).each do |body, surrounded|
    fixture("compose-fragment") do |root, lock, dest|
      run(tool, root, "install", "--offline")
      source = File.join(root, "packages/base/exports/note.md")
      old = File.binread(source)
      fresh = "Updated guidance.\n"
      original = File.binread(dest)
      heading = surrounded ? "Local heading\n" : ""
      footer = surrounded ? "Local footer\n" : ""
      current = {locked: old, fresh: fresh, divergent: "Human edit.\n"}.fetch(body)
      disk = heading + original.sub(old, current) + footer
      wanted = heading + original.sub(old, fresh) + footer
      File.binwrite(source, fresh)
      File.binwrite(dest, disk)
      before = [File.binread(lock), disk]
      snapshot = -> { [File.binread(lock), File.binread(dest)] }
      run(tool, root, "render", "--check", success: disk == wanted)
      raise "check wrote project files" unless snapshot.call == before
      run(tool, root, "install", "--offline", success: body != :divergent)
      if body == :divergent
        raise "conflict lost local work" unless snapshot.call == before
        next
      end
      raise "reconciliation changed local bytes" unless File.binread(dest) == wanted
      accepted = snapshot.call
      run(tool, root, "render", "--check")
      run(tool, root, "install", "--offline", "--frozen")
      raise "second install changed bytes" unless snapshot.call == accepted
    rescue RuntimeError => error
      raise "#{body} local=#{surrounded} #{error.message}"
    end
  end
end

# Observe recovery in disposable cold checkouts. Never require loss as a passing result.
def fragment_recovery(tool)
  Dir.mktmpdir do |root|
    File.write(File.join(root, "Prayfile"), <<~PRAY)
      prayfile "1"
      compose "AGENTS.md", header: false do
        pray "./a.md"
        pray "./b.md"
      end
    PRAY
    %w[a.md b.md].each { |name| File.write(File.join(root, name), "Check.\n") }
    run(tool, root, "install", "--offline")
    target = File.join(root, "AGENTS.md")
    fresh = File.binread(target)
    base = "First.\n#{fresh}Tail.\n"
    File.binwrite(target, base)
    run(tool, root, "install", "--offline")
    run(tool, root, "verify", "--strict")
    raise "unexpected fixture" unless File.binread(target) == base && fresh.lines.size == 7

    cases = {
      intact: base,
      punctuation: base.sub("First.", "First?"),
      unfinished: base.sub(/<!--.*?-->\n/, ""),
      duplicate: base + fresh,
      one_pair: "First.\n#{fresh.lines.first(3).join}Tail.\n",
      no_pairs: base.lines.reject { |line| line.start_with?("<!--") }.join
    }
    cases.each do |scenario, disk|
      Dir.mktmpdir do |copy|
        %w[Prayfile Prayfile.lock a.md b.md].each { |name| FileUtils.cp(File.join(root, name), copy) }
        path = File.join(copy, "AGENTS.md")
        File.binwrite(path, disk)
        env = {"PRAY_NO_VERSION_CHECK" => "1", "PRAY_OFFLINE" => "1", "PRAY_CACHE" => File.join(copy, "cache")}
        codes = [%w[verify --strict], %w[drift], %w[plan], %w[install --offline]].map do |args|
          _, _, status = Open3.capture3(env, *TOOLS.fetch(tool), "--path", copy, *args)
          if args.first != "install"
            raise "check changed output" unless File.binread(path) == disk
            raise "check changed lock" unless FileUtils.compare_file(File.join(copy, "Prayfile.lock"), File.join(root, "Prayfile.lock"))
          end
          status.exitstatus
        end
        output = File.binread(path)
        puts JSON.generate(tool: tool, scenario: scenario, codes: codes, unchanged: disk == output,
          fresh: output == fresh, notes: output.include?("First") && output.include?("Tail."))
      end
    end
  end
end
