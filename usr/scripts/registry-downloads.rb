# frozen_string_literal: true

require "socket"

# Serve only generated fixture bytes. The request path never becomes a filesystem path.
def serve_registry(listener, files, downloads)
  loop do
    peer = listener.accept
    begin
      request = peer.gets
      next unless request

      path = request.split.fetch(1).delete_prefix("/prayers")
      peer.each_line { |line| break if line.strip.empty? }
      body = files[path]
      downloads << path if body && path.end_with?(".praypkg")
      status = body ? "200 OK" : "404 Not Found"
      type = path.end_with?(".json") ? "application/json" : "application/octet-stream"
      peer.write("HTTP/1.1 #{status}\r\nContent-Type: #{type}\r\nContent-Length: #{body.to_s.bytesize}\r\nConnection: close\r\n\r\n")
      peer.write(body) if body
    ensure
      peer.close
    end
  end
rescue IOError, Errno::EBADF
  raise unless listener.closed?
end

def download_checks(tool)
  Dir.mktmpdir do |source|
    RegistryModel.build(source, catalog: RegistryBranches::CATALOG)
    directory = File.join(source, "distribution")
    files = Dir.glob("v1/**/*", base: directory).filter_map do |name|
      file = File.join(directory, name)
      ["/#{name}", File.binread(file)] if File.file?(file)
    end.to_h
    downloads = Queue.new
    TCPServer.open("127.0.0.1", 0) do |listener|
      worker = Thread.new { serve_registry(listener, files, downloads) }
      begin
        check_branch_downloads(tool, listener.addr[1], downloads)
        check_contradiction_downloads(tool, listener.addr[1], downloads)
      ensure
        listener.close
        worker.value
      end
    end
  end
end

def check_branch_downloads(tool, port, downloads)
  Dir.mktmpdir do |root|
    roots = {"a" => "*", "b" => "*", "e" => "1.0.0"}
    expected = RegistryModel.solutions(roots, catalog: RegistryBranches::CATALOG).fetch(0)
    write_download_manifest(root, port, roots)
    run(tool, root, "install")
    packages = PerfectTOML.load_file(File.join(root, "Prayfile.lock")).fetch("package")
    actual = packages.to_h { |entry| [entry.fetch("name").delete_prefix("sample/"), entry.fetch("version")] }
    raise "unexpected graph" unless expected == actual

    cold = Array.new(downloads.size) { downloads.pop }
    raise "unexpected cold downloads #{cold.size}" unless cold.size.between?(expected.size, 9)
    raise "a release was downloaded twice" unless cold.uniq.size == cold.size

    run(tool, root, "install", "--frozen")
    raise "frozen replay downloaded an archive" unless downloads.empty?
  end
end

def check_contradiction_downloads(tool, port, downloads)
  Dir.mktmpdir do |root|
    roots = {"a" => "1.1.0", "b" => "1.1.0", "h" => "*"}
    write_download_manifest(root, port, roots)
    run(tool, root, "install", success: false, exit_code: 3)
    raise "conflicting pins downloaded #{downloads.size} archives" if downloads.size > roots.size
    raise "refusal wrote a lock" if File.exist?(File.join(root, "Prayfile.lock"))
  end
end

def write_download_manifest(root, port, roots)
  declarations = roots.map { |name, rule| %(  pray "sample/#{name}", "#{rule}", source: "dist") }
  File.write(File.join(root, "Prayfile"), <<~MANIFEST)
    prayfile "1"
    source "dist", "http://127.0.0.1:#{port}"
    compose "A.md" do
    #{declarations.join("\n")}
    end
  MANIFEST
end
