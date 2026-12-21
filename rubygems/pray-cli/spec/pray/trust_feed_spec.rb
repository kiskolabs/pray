# frozen_string_literal: true

require "spec_helper"
require "socket"

RSpec.describe Pray::Trust do
  it "applies the HTTP body ceiling to downloaded trust lists" do
    stub_const("Pray::ResourceLimits::MAX_HTTP_RESPONSE_BYTES", 8)
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new do
      socket = server.accept
      socket.gets("\r\n\r\n")
      socket.write("HTTP/1.1 200 OK\r\nContent-Length: 9\r\nConnection: close\r\n\r\n123456789")
    ensure
      socket&.close
    end
    url = "http://127.0.0.1:#{server.addr[1]}/keys.txt"
    expect { described_class.fetch_compromised_feed(url) }.to raise_error(Pray::Error, /exceeds/)
  ensure
    server&.close
    thread&.kill
  end
end
