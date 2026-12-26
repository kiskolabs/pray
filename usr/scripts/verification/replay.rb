# frozen_string_literal: true

require "json"
require "net/http"
require "socket"
require_relative "clients"

def serve(tool, root)
  host = "127.0.0.1"
  port = TCPServer.open(host, 0) { |server| server.addr[1] }
  pid = spawn({"PRAY_NO_VERSION_CHECK" => "1"}, *TOOLS.fetch(tool), "serve", "--root", root,
    "--host", host, "--port", port.to_s, out: File::NULL)
  http = Net::HTTP.new(host, port, nil)
  http.read_timeout = 4
  100.times do
    begin
      http.get("/health")
      break
    rescue Errno::ECONNREFUSED
      # Wait for the process to bind the listener.
    end
    sleep 0.05
  end
  yield(http)
ensure
  if pid
    Process.kill("TERM", pid)
    Process.wait(pid)
  end
end

def replay(tool, root)
  FileUtils.mkdir_p("#{root}/v1/packages/sample")
  template = File.read("fixtures/resolver/registry-distribution/distribution/v1/packages/sample/base.json")
  rows = {}
  serve(tool, root) do |http|
    fetch = ->(query) { http.get("/v1/sync/index?#{query}") }
    [["old", 0], ["first", 123], ["earlier-name", 123], ["later", 124]].each do |suffix, second|
      name = "sample/#{suffix}"
      rows[name] = second
      package = JSON.parse(template).merge("name" => name)
      package["versions"][0]["published_at"] = second
      File.write("#{root}/v1/packages/#{name}.json", JSON.generate(package))
      File.write("#{root}/v1/index.json", JSON.generate(spec: "prayfile-distribution-1", packages: rows.keys))
      ["", "since=123", "replay_from=0", "replay_from=123", "replay_from=124"].each do |query|
        result = fetch.call(query)
        raise "#{query} HTTP #{result.code}" unless result.code == "200"
        reply = JSON.parse(result.body)
        minimum = query == "since=123" ? 124 : query.split("=").last.to_i
        expected = rows.select { |_, value| value >= minimum }.sort
        actual = reply.fetch("packages").map { |r| [r.fetch("name"), Integer(r.fetch("updated_at"))] }.sort
        raise "#{query} #{reply}" unless actual == expected && reply["sync_version"] == second
      end
    end
    %w[since=-1 since=x replay_from= replay_from=1.2 replay_from=1&since=0 replay_from=1&replay_from=1].each do |query|
      raise "invalid #{query}" unless fetch.call(query).code == "400"
    end
  end
end

errors = TOOLS.keys.filter_map do |tool|
  Dir.mktmpdir { |root| replay(tool, root) }
  puts "#{tool} federation replay passed"
  nil
rescue StandardError => e
  "#{tool}: #{e.message}"
end
abort errors.join("\n") unless errors.empty?
