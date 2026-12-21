# frozen_string_literal: true

require "open3"
require "openssl"
require "socket"
require "timeout"

module PlatformTrust
  module_function

  def certificate(serial, parent: nil, address: "127.0.0.1", expired: false)
    key = OpenSSL::PKey::RSA.new(2048)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = serial
    cert.subject = OpenSSL::X509::Name.parse(parent ? "/CN=localhost" : "/CN=Pray test root")
    cert.issuer = parent ? parent.first.subject : cert.subject
    cert.public_key = key.public_key
    cert.not_before = Time.now - 7200
    cert.not_after = Time.now + (expired ? -3600 : 3600)

    extensions = OpenSSL::X509::ExtensionFactory.new
    extensions.subject_certificate = cert
    extensions.issuer_certificate = parent ? parent.first : cert
    cert.add_extension(extensions.create_extension("basicConstraints", parent ? "CA:FALSE" : "CA:TRUE", true))
    usage = parent ? "digitalSignature,keyEncipherment" : "keyCertSign,cRLSign"
    cert.add_extension(extensions.create_extension("keyUsage", usage, true))
    cert.add_extension(extensions.create_extension("subjectKeyIdentifier", "hash"))
    if parent
      cert.add_extension(extensions.create_extension("extendedKeyUsage", "serverAuth"))
      cert.add_extension(extensions.create_extension("subjectAltName", "IP:#{address}"))
    end
    cert.sign(parent ? parent.last : key, OpenSSL::Digest.new("SHA256"))
    [cert, key]
  end

  def serve(socket, identity, trusted)
    context = OpenSSL::SSL::SSLContext.new
    context.cert, context.key = identity
    client = OpenSSL::SSL::SSLSocket.new(socket.accept, context)
    client.sync_close = true
    client.accept
    abort "unexpected TLS acceptance" unless trusted
    while (line = client.gets)
      break if line == "\r\n"
    end
    client.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
  rescue OpenSSL::SSL::SSLError, Errno::ECONNRESET, Errno::EPIPE
    raise if trusted
    :rejected
  ensure
    client&.close
  end

  def check_first_connection(binary)
    root = certificate(1)
    identity = certificate(2, parent: root)
    TCPServer.open("127.0.0.1", 0) do |socket|
      server = Thread.new do
        Timeout.timeout(25) { 2.times { serve(socket, identity, true) } }
      end
      _, error, status = Open3.capture3(binary, socket.addr[1].to_s, stdin_data: root.first.to_der, binmode: true)
      abort "first TLS connection failed (#{status}): #{error}" unless status.success?
      server.value
    ensure
      server&.kill&.join
    end
  end

  def run
    root = certificate(1)
    valid = certificate(2, parent: root)
    expired = certificate(3, parent: root, expired: true)
    wrong_host = certificate(4, parent: root, address: "127.0.0.2")
    Timeout.timeout(30) do
      TCPServer.open("127.0.0.1", 0) do |socket|
        puts socket.addr[1], [root.first.to_der].pack("m0")
        $stdout.flush
        serve(socket, valid, false)
        serve(socket, valid, true)
        serve(socket, expired, false)
        serve(socket, wrong_host, false)
        serve(socket, valid, true)
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  ARGV.empty? ? PlatformTrust.run : PlatformTrust.check_first_connection(ARGV.fetch(0))
end
