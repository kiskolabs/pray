# frozen_string_literal: true

# Compare consumers of one writer's exact bytes, including preview identifiers.
def check_transitions(model, tools)
  Dir.mktmpdir do |root|
    model.write(root)
    paths = %w[Prayfile Prayfile.lock A.md].map { |file| File.join(root, file) }
    paths.concat(Dir.glob(File.join(root, "*", "*")).select { |path| File.file?(path) })
    snapshot = -> { paths.map { |path| File.binread(path) } }
    execute = lambda do |tool, *args, success: true|
      Dir.mktmpdir do |cache|
        env = {"PRAY_CACHE" => cache, "PRAY_NO_VERSION_CHECK" => "1"}
        out, err, status = Open3.capture3(env, *tools.fetch(tool), "--path", root, *args)
        raise "#{tool} #{args.join(" ")} exited #{status.exitstatus} #{err}" unless status.success? == success
        out
      end
    end

    execute.call(tools.keys.first, "install", "--offline")
    original = snapshot.call
    plans = tools.keys.to_h do |tool|
      [["install", "--frozen", "--offline"], ["verify", "--strict"], ["render", "--check"], ["install", "--offline"]].each do |args|
        execute.call(tool, *args)
        raise "#{tool} #{args.join(" ")} changed the project" unless original == snapshot.call
      end
      report = JSON.parse(execute.call(tool, "update", "--dry-run", "--json"))
      raise "#{tool} preview wrote files" unless original == snapshot.call
      report.fetch("plan").fetch("packages").each do |package|
        clauses = package.fetch("to").fetch("constraint").split(",")
        raise "#{tool} repeated a constraint for #{package.fetch("name")}" unless clauses == clauses.uniq
      end
      [tool, report.fetch("plan_id")]
    end
    raise "inconsistent plans #{plans.inspect}" unless plans.values.uniq.one?

    tools.each_key do |tool|
      execute.call(tool, "update", "--expect", plans.fetch(tool))
      raise "#{tool} rewrote an equivalent project" unless original == snapshot.call
    end

    File.open(paths.first, "a") { |file| file.puts "# changed after review" }
    edited = snapshot.call
    tools.each_key do |tool|
      execute.call(tool, "update", "--expect", plans.fetch(tool), success: false)
      raise "#{tool} applied a stale plan" unless edited == snapshot.call
    end
  end
end
