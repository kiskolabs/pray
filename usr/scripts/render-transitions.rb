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
