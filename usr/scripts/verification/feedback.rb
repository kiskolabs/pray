# frozen_string_literal: true

require "json"
require "net/http"
require "socket"
require_relative "clients"

def receiver(tool, directory)
  host = "127.0.0.1"
  port = TCPServer.open(host, 0) { |socket| socket.addr[1] }
  http = Net::HTTP.new(host, port, nil)
  http.read_timeout = 4
  url = "http://#{host}:#{port}"
  FileUtils.cp_r("fixtures/resolver/registry-distribution/distribution", directory)
  stamp = File.basename(directory, '.*') + port.to_s
  File.write("#{directory}/v1/artifacts/test-stamp", stamp)
  pid = spawn(*TOOLS.fetch(tool), "serve", "--host", host, "--port", port.to_s, "--root", directory,
    out: File::NULL)
  ready = 100.times.any? do
    begin
      raise "wrong listener" unless http.get("/v1/artifacts/test-stamp").body == stamp
      true
    rescue Errno::ECONNREFUSED
      sleep 0.05
      false
    end
  end
  raise "#{tool} server failed to start" unless ready
  yield(http, url)
ensure
  if pid
    Process.kill("TERM", pid) rescue nil
    Process.wait(pid)
  end
end

def submissions(root)
  Dir["#{root}/*/v1/confessions.jsonl"].sort.flat_map do |file|
    File.readlines(file).map { |line| [File.basename(File.dirname(file, 2)), JSON.parse(line)] }
  end
end

def refuse_redirect(client, project, destination)
  TCPServer.open("127.0.0.1", 0) do |listener|
    origin = "http://127.0.0.1:#{listener.addr[1]}"
    responder = Thread.new do
      socket = listener.accept
      begin
        size = 0
        while (line = socket.gets) && line != "\r\n"
          size = Regexp.last_match(1).to_i if line =~ /Content-Length: (\d+)/i
        end
        socket.read(size)
        socket.write("HTTP/1.1 307 Temporary Redirect\r\nLocation: #{destination}/v1/confessions\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
      ensure
        socket.close
      end
    end
    code, _, error = invoke(client, project, "confess", "sample/base", "--accepted", "--url", origin)
    raise "#{client} followed a feedback redirect" if code.zero? || !error.include?("unconfirmed")
    raise "recipient did not receive request" unless responder.join(3)&.value
  ensure
    responder&.kill
  end
end

def check_sender(client, root, sources)
  project = Dir.mktmpdir("project", root)
  declarations = sources.map { |name, url| %(source "#{name}", "#{url}") }.join("\n")
  manifest = File.read("fixtures/resolver/registry-distribution/Prayfile").sub(/^source .+$/, declarations)
  if sources.keys.first == "dist"
    manifest = manifest.sub('source "dist"', 'source "sample"').sub(', source: "dist"', "")
  end
  File.write("#{project}/Prayfile", manifest)
  code, _, error = invoke(client, project, "install")
  raise error unless code.zero?
  lock = File.binread("#{project}/Prayfile.lock")
  span = File.read("#{project}/INSTRUCTIONS.md")[/pray:([a-f0-9]{8})/, 1] or raise "no span"
  before = submissions(root)
  refuse_redirect(client, project, sources.fetch("other")) if sources.keys.first == "other"
  raise "forwarded feedback" unless submissions(root) == before
  [%w[sample/base], %w[sample/base --accepted --rejected], %w[--from-lock missing --accepted],
    %w[sample/base --rejected --version 9.0.0], ["sample/base", "--from-lock", span, "--accepted"]].each do |args|
    code, _, error = invoke(client, project, "confess", *args)
    raise "#{client} accepted #{args}" if code.zero? || error.empty? || submissions(root) != before
  end
  code, out, error = invoke(client, project, "confess", "--from-lock", span, "--rejected", "--note", "private note")
  raise "#{client} delivery: #{error}" unless code.zero? && (out + error).include?(sources.fetch("dist"))
  rows = submissions(root)
  raise "wrong delivery count" unless rows.size == before.size + 1
  site, row = rows.last
  expected = ["sample/base", "1.0.0", "rejected", span, "private note"]
  raise "misdelivery" unless site == "dist" && row.values_at("package", "version", "status", "span_id", "note") == expected
  raise "changed lock" unless lock == File.binread("#{project}/Prayfile.lock")
end

TOOLS.each_key do |server|
  Dir.mktmpdir do |root|
    receiver(server, "#{root}/other") do |_, other|
      receiver(server, "#{root}/dist") do |http, dist|
        sources = {"other" => other, "dist" => dist}
        TOOLS.each_key do |client|
          [sources, sources.to_a.reverse.to_h].each { |order| check_sender(client, root, order) }
          puts "#{client} -> #{server} both source orders passed"
        end
        before = submissions(root)
        ["{", "{}", '{"package":"sample/base","version":"1","status":"unknown"}'].each do |invalid|
          raise "invalid feedback accepted" unless http.post("/v1/confessions", invalid).code == "400"
        end
        raise "invalid record stored" unless submissions(root) == before
        raise "public log" unless http.get("/v1/confessions.jsonl").code == "404"
        raise "public note" if http.get("/packages/sample/base").body.include?("private note")
      end
    end
  end
end
