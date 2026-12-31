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

# Exercise cold checkouts with only the recipe, lock, sources and destination.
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
      ignore_only: "<!-- pray:0 ignore-comments -->\nLocal\n",
      orphan_only: "<!-- pray:other -->\nLocal\n<!-- pray:other -->\n",
      whitespace: " \r\n",
      empty: "",
      missing: nil,
      no_pairs: base.lines.reject { |line| line.start_with?("<!--") }.join
    }
    cases.each do |scenario, disk|
      Dir.mktmpdir do |copy|
        %w[Prayfile Prayfile.lock a.md b.md].each { |name| FileUtils.cp(File.join(root, name), copy) }
        path = File.join(copy, "AGENTS.md")
        File.binwrite(path, disk) if disk
        snapshot = -> { [File.binread(File.join(copy, "Prayfile.lock")), File.exist?(path) && File.binread(path)] }
        before = snapshot.call
        intact = %i[intact punctuation].include?(scenario)
        refused = %i[unfinished duplicate no_pairs ignore_only orphan_only whitespace].include?(scenario)
        env = {"PRAY_NO_VERSION_CHECK" => "1", "PRAY_OFFLINE" => "1", "PRAY_CACHE" => File.join(copy, "cache")}
        codes = [%w[verify --strict], %w[drift], %w[plan], %w[install --offline]].map do |args|
          _, error, status = Open3.capture3(env, *TOOLS.fetch(tool), "--path", copy, *args)
          if refused || args.first != "install"
            raise "#{scenario} #{args} wrote files" unless snapshot.call == before
          end
          check_recovery_advice(args, error) if scenario == :no_pairs
          status.exitstatus
        end
        expected = [intact ? 0 : 6] * 2 + [refused ? 5 : 0] * 2
        raise "#{scenario} exit codes #{codes} differ from #{expected}" unless codes == expected

        output = File.binread(path)
        puts JSON.generate(tool: tool, scenario: scenario, codes: codes, unchanged: disk == output,
          fresh: output == fresh, notes: output.include?("First") && output.include?("Tail."))
        if scenario == :no_pairs
          [%w[render --check], %w[install --frozen], %w[install --locked], %w[update --dry-run],
            %w[update], %w[apply], %w[render]].each do |args|
            run(tool, copy, *args, success: false, env: env) { |error| check_recovery_advice(args, error) }
            raise "#{args} wrote files" unless snapshot.call == before
          end
        end
        next if refused

        raise "changed local text" if intact && disk != output
        raise "lost notes" if scenario == :one_pair && !(output.start_with?("First.") && output.end_with?("Tail.\n"))
        raise "failed to regenerate" if %i[missing empty].include?(scenario) && output != fresh
        run(tool, copy, "verify", "--strict")
      end
    end
  end
end

def check_recovery_advice(args, error)
  raise "unsafe advice for #{args}" unless error.include?("outside the project") && error.include?("AGENTS.md")
  raise "disclosed local text" if error.include?("First.") || error.include?("Tail.")
end

def replace_markers(tool)
  fixture("compose-fragment") do |root, _, dest|
    run(tool, root, "install")
    old = File.read(dest)
    File.write(dest, "Local heading\n#{old}Local footer\n")
    spec = File.join(root, "packages/base/base.prayspec")
    File.write(spec, File.read(spec).sub('"note" =>', '"renamed" =>'))
    run(tool, root, "install")
    fresh = File.read(dest)
    raise "old ID retained" if fresh.include?(old.lines.first)
    raise "lost notes" unless fresh.start_with?("Local heading\n") && fresh.end_with?("Local footer\n")
    run(tool, root, "install", "--frozen")
    manifest = File.join(root, "Prayfile")
    File.write(File.join(root, "extra.md"), "Extra\n")
    File.write(manifest, File.read(manifest).sub("  pray ", "  pray \"extra.md\"\n  pray "))
    run(tool, root, "install")
    raise "lost heading when adding a marker" unless File.read(dest).start_with?("Local heading\n")
  end
end
