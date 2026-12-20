# frozen_string_literal: true

require "socket"

def check_owner_recovery(tool)
  pid = Process.spawn(RbConfig.ruby, "-e", "exit")
  Process.wait(pid)
  dead = {version: 1, pid: pid, host: Socket.gethostname, token: "a" * 32}
  live = dead.merge(pid: Process.pid)
  claim = dead.merge(token: "b" * 32)
  cases = {
    live: [live], foreign: [dead.merge(host: "different-host.invalid")],
    invalid: [nil], array: [dead.merge(token: ["a" * 32])],
    uppercase: [dead.merge(token: "A" * 32)],
    reclaiming: [dead, live.merge(token: "b" * 32)],
    dead: [dead], interrupted: [dead, claim]
  }
  failures = []
  cases.each do |name, owners|
    fixture("compose-fragment") do |root, lock, dest|
      directory = File.join(root, ".pray/write-state")
      FileUtils.mkdir_p(directory)
      paths = ["owner", "reclaim-#{dead.fetch(:token)}"].map { |file| File.join(directory, file) }
      owners.each_with_index { |owner, index| File.write(paths[index], JSON.generate(owner)) }
      snapshot = -> { [*paths, lock, dest].map { |path| File.binread(path) if File.file?(path) } }
      before = snapshot.call
      recover = %i[dead interrupted].include?(name)
      run(tool, root, "install", "--offline", success: recover, exit_code: recover ? 0 : 5)
      if recover
        raise "owner or claim survived" if paths.any? { |path| File.exist?(path) }
        raise "install incomplete" unless File.file?(lock) && File.file?(dest)
      else
        raise "refusal changed project" unless before == snapshot.call
      end
    end
  rescue RuntimeError => error
    failures << "#{name}: #{error.message.lines.first}"
  end
  raise failures.join unless failures.empty?
end
