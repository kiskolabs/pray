# frozen_string_literal: true

def starter_matrix(tool)
  Dir.mktmpdir do |root|
    run(tool, root, "init", "--targets", "../outside", success: false, exit_code: 2)
    raise "wrote invalid starter" if File.exist?(File.join(root, "Prayfile"))
  end
  [[], ["--targets", "tool_a,tool_b"]].each do |args|
    Dir.mktmpdir do |root|
      run(tool, root, "init", *args)
      targets = JSON.parse(run(tool, root, "manifest")).fetch("targets")
      expected = args.empty? ? ["INSTRUCTIONS.md"] : %w[INSTRUCTIONS.md TOOL_B.md]
      raise "starter destinations" unless targets.flat_map { |t| t["outputs"] }.sort == expected
      raise "legacy starter" if targets.any? { |t| t["mode"] == "legacy" }
      run(tool, root, "install", "--offline") { |err| raise "deprecated starter" if err.match?(/deprecat/i) }
      run(tool, root, "init", success: false)
    end
  end
end

def publisher_matrix(writer)
  ['publish "default", path: "prayers"', <<~PRAY].each do |declaration|
    publish "selected", "https://prayers.a403e82c" do
      pray "sample/base"
    end
  PRAY
    fixture("compose-fragment") do |root, lock, dest|
      File.open(File.join(root, "Prayfile"), "a") { |file| file.puts declaration }
      run(writer, root, "install", "--offline")
      before = [File.binread(lock), File.binread(dest)]
      TOOLS.each_key do |reader|
        run(reader, root, "verify", "--strict")
        run(reader, root, "install", "--frozen", "--offline")
        run(reader, root, "render", "--check")
        raise "publisher check modified files" unless [File.binread(lock), File.binread(dest)] == before
      end
    end
  end
end

def mixed_ownership(tool)
  Dir.mktmpdir do |root|
    File.write(File.join(root, "note.md"), "Local input\n")
    manifest = File.join(root, "Prayfile")
    output = File.join(root, "AGENTS.md")
    recipe = <<~PRAY
      prayfile "1"
      compose "AGENTS.md", header: false do
        pray "./note.md"
      end
    PRAY
    File.write(manifest, recipe.sub("header: false", "markers: false"))
    run(tool, root, "install", "--offline", success: false, exit_code: 2)
    raise "unsupported marker override wrote a file" if File.exist?(output)
    File.write(manifest, recipe)
    run(tool, root, "install", "--offline")
    text = File.read(output)
    raise "unexpected banner" if text.include?("ignore-comments")
    lines = text.lines
    raise "local input missing its marker pair" unless lines.size == 3 && lines.first == lines.last &&
      lines.first.start_with?("<!-- pray:") && lines[1] == "Local input\n"
    run(tool, root, "verify", "--strict")
  end
  fixture("compose-fragment") do |root, lock, dest|
    run(tool, root, "install", "--offline")
    File.open(dest, "a") { |file| file.puts "Local notes" }
    before = [File.binread(lock), File.binread(dest)]
    run(tool, root, "verify", "--strict")
    run(tool, root, "drift")
    run(tool, root, "render", "--check")
    run(tool, root, "install", "--frozen", "--offline")
    run(tool, root, "install", "--offline")
    raise "local text or lock changed" unless [File.binread(lock), File.binread(dest)] == before
  end
end
