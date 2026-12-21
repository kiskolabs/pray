# frozen_string_literal: true

require "json"
require "open3"
require "tmpdir"
require_relative "../../crates/pray-cli/tests/support/platform_trust"

abort "macOS time -l required" unless RUBY_PLATFORM.include?("darwin")
samples = Integer(ENV.fetch("PRAY_PRESSURE_SAMPLES", "5"))
abort "at least three samples required" unless samples >= 3
binaries = ARGV.empty? ? ["target/release/pray"] : ARGV
root = PlatformTrust.certificate(1)
identity = PlatformTrust.certificate(2, parent: root)

def measure(binary, socket, identity)
  Dir.mktmpdir("pray-tls-") do |dir|
    env = {"PRAY_HOME" => dir, "PRAY_USER_HOME" => dir, "PRAY_CACHE" => dir,
           "PRAY_NO_VERSION_CHECK" => "1", "NO_PROXY" => "127.0.0.1", "no_proxy" => "127.0.0.1"}
    url = "https://127.0.0.1:#{socket.addr[1]}"
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    server = Thread.new do
      Timeout.timeout(10) { PlatformTrust.serve(socket, identity, false) }
    end
    _, log, status = Open3.capture3(env, "/usr/bin/time", "-l", binary, "--path", dir, "search", "sample", "--url", url)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
    abort "expected TLS refusal" unless server.value == :rejected && status.exitstatus == 7
    bytes = Integer(log[/([0-9]+)\s+maximum resident set size/, 1])
    {wall_ms: (elapsed * 1000).round(3), peak_rss_bytes: bytes}
  end
end

results = binaries.to_h { |path| [path, []] }
TCPServer.open("127.0.0.1", 0) do |socket|
  samples.times do |index|
    binaries.rotate(index).each do |binary|
      results.fetch(binary) << measure(binary, socket, identity)
    end
  end
end
puts JSON.generate(workload: "loopback_untrusted_issuer", samples: results)
