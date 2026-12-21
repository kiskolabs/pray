# frozen_string_literal: true

require "spec_helper"
require "fileutils"

RSpec.describe Pray::Serve do
  let(:workspace) { Dir.mktmpdir("pray-serve-") }

  after do
    FileUtils.rm_rf(workspace)
  end

  it "refuses oversized request lines and incomplete headers before dispatch" do
    limit = Pray::ResourceLimits::MAX_SERVE_HEADER_BYTES
    ["GET /health HTTP/1.1" + (" " * limit), "GET /health HTTP/1.1\r\nX: value\r\n",
      "GET /health HTTP/1.1\r\n" + (" " * limit) + "\r\n"].each do |request|
      socket = StringIO.new(request)
      expect { described_class.handle_connection(workspace, socket) }.to raise_error(Pray::Error)
    end
  end

  describe ".dispatch_request" do
    let(:root) { File.join(workspace, "dist") }

    before do
      FileUtils.mkdir_p(File.join(root, "v1"))
      File.write(File.join(root, "v1", "index.json"), "{}")
    end

    it "serves files inside the distribution root" do
      response = described_class.dispatch_request(root, "GET", "/v1/index.json")
      expect(response).to include("200 OK")
      expect(response).to include("{}")
    end

    it "does not include the filesystem root in the index page" do
      response = described_class.dispatch_request(root, "GET", "/")
      expect(response).to include("200 OK")
      expect(response).not_to include(root)
    end

    it "rejects sibling paths that share a prefix with the root" do
      sibling = File.join(workspace, "dist-private")
      FileUtils.mkdir_p(sibling)
      File.write(File.join(sibling, "secret.txt"), "secret")

      response = described_class.dispatch_request(root, "GET", "/../dist-private/secret.txt")
      expect(response).to include("404 Not Found")
    end

    it "returns partial content for a satisfiable Range" do
      File.write(File.join(root, "v1", "index.json"), "abcdefgh")
      response = described_class.dispatch_request(
        root, "GET", "/v1/index.json", "", "range" => "bytes=2-4"
      )
      expect(response).to include("206 Partial Content")
      expect(response).to include("Content-Range: bytes 2-4/8")
      expect(response).to end_with("cde")
    end

    it "returns partial content when the Range starts at the first byte" do
      File.write(File.join(root, "v1", "index.json"), "abcdefgh")
      response = described_class.dispatch_request(
        root, "GET", "/v1/index.json", "", "range" => "bytes=0-2"
      )
      expect(response).to include("206 Partial Content")
      expect(response).to include("Content-Range: bytes 0-2/8")
      expect(response).to end_with("abc")
    end

    it "rejects paths outside the distribution root" do
      outside = File.join(workspace, "outside")
      FileUtils.mkdir_p(outside)
      File.write(File.join(outside, "secret.txt"), "secret")

      response = described_class.dispatch_request(root, "GET", "/../../outside/secret.txt")
      expect(response).to include("404 Not Found")
    end

    it "does not serve private files or follow public symlinks" do
      FileUtils.mkdir_p(File.join(root, ".pray"))
      File.write(File.join(root, ".pray/auth.db"), "secret")
      FileUtils.mkdir_p(File.join(root, "v1/artifacts"))
      File.symlink(File.join(root, ".pray/auth.db"), File.join(root, "v1/artifacts/leak"))

      expect(described_class.dispatch_request(root, "GET", "/.pray/auth.db")).to include("404 Not Found")
      expect(described_class.dispatch_request(root, "GET", "/v1/artifacts/leak")).to include("404 Not Found")
      expect(
        described_class.dispatch_request(root, "GET", "/v1/artifacts/../../.pray/auth.db")
      ).to include("404 Not Found")
    end
  end

  describe ".service_unavailable" do
    it "returns a 503 response body" do
      response = described_class.service_unavailable
      expect(response).to include("503 Service Unavailable")
      expect(response).to include("too many connections")
    end
  end

  describe ".validate_body_length!" do
    it "rejects request bodies above the server ceiling" do
      expect do
        described_class.validate_body_length!(17 * 1024 * 1024)
      end.to raise_error(Pray::Error, /request body exceeds/)
    end
  end
end
