# frozen_string_literal: true

require_relative "selection-model"

# Two active spans around a retired one. The local and orphan bytes are opaque.
def span_matrix(tool)
  failures = []
  [:old, :fresh, :edit].repeated_permutation(2).to_a.product([false, true]).each do |states, edited|
    Dir.mktmpdir do |root|
      SelectionModel.new("name" => "spans", "roots" => %w[a b c]).write(root)
      run(tool, root, "install", "--offline")
      manifest, lock, dest = %w[Prayfile Prayfile.lock A.md].map { |file| File.join(root, file) }
      original = File.binread(manifest)
      File.binwrite(manifest, original.lines.reject { |line| line.include?("sample/b") }.join)
      lines = File.binread(dest).lines
      spans = PerfectTOML.load_file(lock).fetch("managed_span").to_h do |span|
        [span.fetch("package").split("/").last, lines[(span.fetch("open_line") - 1)...span.fetch("close_line")].join]
      end
      old = spans.fetch("b")
      retired = edited ? old.sub("Text b\n", "Human edit\r\n\r\n") : old
      orphan = "<!-- pray:unowned1 -->\r\nKeep this.\r\n\r\n<!-- pray:unowned1 -->\r\n"
      make_layout = lambda do |bodies, middle|
        left, right = %w[a c].zip(bodies).map do |name, state|
          text = {old: "Text #{name}", fresh: "Fresh #{name}", edit: "Human #{name}"}.fetch(state)
          spans.fetch(name).sub("Text #{name}", text)
        end
        "Local\r\n#{left}Between\r\n#{middle}#{orphan}#{right}Footer".b
      end
      %w[a c].each { |name| File.write(File.join(root, name, "note.md"), "Fresh #{name}\n") }
      disk = make_layout.call(states, retired)
      wanted = make_layout.call([:fresh, :fresh], edited ? retired : "")
      File.binwrite(dest, disk)
      snapshot = -> { [File.binread(lock), File.binread(dest)] }
      before = snapshot.call
      run(tool, root, "render", "--check", success: disk == wanted)
      raise "check wrote files" unless snapshot.call == before
      conflict = states.include?(:edit)
      run(tool, root, "install", "--offline", success: !conflict, exit_code: conflict ? 5 : 0)
      if conflict
        raise "partial reconciliation" unless snapshot.call == before
        next
      end
      raise "changed preserved bytes: #{File.binread(dest).inspect}" unless File.binread(dest) == wanted
      accepted = snapshot.call
      run(tool, root, "render", "--check")
      run(tool, root, "install", "--frozen", "--offline")
      run(tool, root, "verify", "--strict", success: false, exit_code: 6)
      raise "second install changed state" unless accepted == snapshot.call
      if edited
        File.binwrite(manifest, original)
        run(tool, root, "install", "--offline", success: false, exit_code: 5)
        raise "reintroduction lost an edit" unless accepted == snapshot.call
        restored = wanted.sub(retired, old)
        File.binwrite(dest, restored)
        run(tool, root, "install", "--offline")
        raise "identical reintroduction changed text" unless File.binread(dest) == restored
      end
    end
  rescue RuntimeError => error
    failures << "#{states.inspect} edited=#{edited} #{error.message}"
  end
  raise failures.join("\n") unless failures.empty?
end

def inspect_span
  fixture("compose-fragment") do |root, lock, dest|
    run(:rust, root, "install")
    FileUtils.mv(File.join(root, "packages"), File.join(root, "unavailable"))
    id = File.read(dest)[/pray:([a-f0-9]+)/, 1]
    bytes = File.binread(lock)
    ["2", id].each do |selector|
      result, error, status = Open3.capture3("ruby", "usr/reports/locked-span.rb", root, "INSTRUCTIONS.md", selector)
      raise error unless status.success?
      report = JSON.parse(result)
      raise "wrong origin" unless report.fetch("package") == "sample/base" && report.fetch("export") == "note"
      raise "false proof" unless report.fetch("source_check") == "not_checked" && report.fetch("findings").empty?
    end
    File.write(dest, "Local paragraph.\n" * 6 + File.read(dest))
    ["current:2", "current:8", "locked:2", "pray:#{id}"].each do |selector|
      result, error, status = Open3.capture3("ruby", "usr/reports/locked-span.rb", root, "INSTRUCTIONS.md", selector)
      raise error unless status.success?
      data = JSON.parse(result)
      raise "source overclaim" unless data["source_check"] == "not_checked"
      if selector == "current:2"
        raise "false origin" unless data["ownership"] == "local" && !data.key?("package")
      else
        raise "coordinate mismatch" unless data["locked_lines"] == [1, 3] && data["current_lines"] == [7, 9] && data["marker"] == id
      end
    end
    File.write(dest, File.read(dest).sub("Keep the lock", "Local edit"))
    result, _, status = Open3.capture3("ruby", "usr/reports/locked-span.rb", root, "INSTRUCTIONS.md", id)
    raise "missed edit" if status.success? || !JSON.parse(result).fetch("findings").include?("custom_implementation")
    File.write(dest, File.read(dest) * 2)
    result, _, status = Open3.capture3("ruby", "usr/reports/locked-span.rb", root, "INSTRUCTIONS.md", id)
    raise "ambiguous origin" if status.success? || JSON.parse(result).key?("package") || result.include?("Local edit")
    raise "modified lock" unless File.binread(lock) == bytes
  end
end
