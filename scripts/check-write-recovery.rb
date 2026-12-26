# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

repository = File.expand_path("..", __dir__)
build, status = Open3.capture2(
  "cargo", "test", "--locked", "-p", "pray-core", "--test", "write_transaction",
  "--no-run", "--message-format=json-render-diagnostics", chdir: repository
)
abort "could not build the Rust write_transaction test" unless status.success?
rust_test = build.each_line.filter_map do |line|
  artifact = JSON.parse(line)
  artifact["executable"] if artifact.dig("target", "name") == "write_transaction"
end.last
abort "missing Rust write_transaction test executable" unless rust_test

typescript = File.join(repository, "npmjs/pray-core/dist/transaction/index.js")
abort "build the TypeScript core first" unless File.file?(typescript)

ruby_script = <<~RUBY
  require "pray"
  root, action = ARGV
  if %w[displace same delete].include?(action)
    rename = File.method(:rename)
    File.define_singleton_method(:rename) do |from, to|
      action == "delete" ? File.unlink(from) : File.write(from, action == "same" ? "intermediate" : "operator edit")
      rename.call(from, to)
      exit! 92 if action == "displace"
    end
  elsif action == "link"
    injected = false
    link = File.method(:link)
    File.define_singleton_method(:link) do |from, to|
      if !injected && File.basename(to) == "Prayfile"
        injected = true
        File.write(to, "intermediate")
      end
      link.call(from, to)
    end
  end
  Pray::Transaction.run(root) do
    if action != "recover"
      Pray::Transaction.write_file(File.join(root, "Prayfile"), "intermediate")
      exit! 91 if action == "first"
      File.write(File.join(root, "Prayfile"), "operator edit") if action == "edit"
      Pray::Transaction.write_file(File.join(root, "Prayfile"), "candidate")
      exit! 91 if action == "second"
      next if action == "edit"
      Pray::Transaction.write_file(File.join(root, "output"), "created")
      exit! 91
    end
  end
RUBY
typescript_script = <<~JAVASCRIPT
  import fs, {writeFileSync} from "node:fs";
  import {syncBuiltinESMExports} from "node:module";
  import {runTransaction, writeProjectFile} from #{typescript.to_json};
  const [root, action] = process.argv.slice(1);
  if (["displace", "same", "delete"].includes(action)) {
    const rename = fs.renameSync;
    fs.renameSync = (from, to) => {
      if (action === "delete") fs.unlinkSync(from);
      else writeFileSync(from, action === "same" ? "intermediate" : "operator edit");
      rename(from, to);
      if (action === "displace") process.exit(92);
    };
    syncBuiltinESMExports();
  } else if (action === "link") {
    let injected = false;
    const link = fs.linkSync;
    fs.linkSync = (from, to) => {
      if (!injected && to.endsWith("/Prayfile")) {
        injected = true;
        writeFileSync(to, "intermediate");
      }
      link(from, to);
    };
    syncBuiltinESMExports();
  }
  runTransaction(root, () => {
    if (action !== "recover") {
      writeProjectFile(root + "/Prayfile", "intermediate");
      if (action === "first") process.exit(91);
      if (action === "edit") writeFileSync(root + "/Prayfile", "operator edit");
      writeProjectFile(root + "/Prayfile", "candidate");
      if (action === "second") process.exit(91);
      if (action === "edit") return;
      writeProjectFile(root + "/output", "created");
      process.exit(91);
    }
  });
JAVASCRIPT

invoke = lambda do |implementation, root, action|
  environment = {"PRAY_TRANSACTION_TEST_ROOT" => root, "PRAY_TRANSACTION_TEST_ACTION" => action}
  command = case implementation
  when "rust" then [rust_test, "--exact", "crash_child", "--nocapture"]
  when "typescript" then ["node", "--input-type=module", "-e", typescript_script, root, action]
  when "ruby"
    environment["BUNDLE_GEMFILE"] = File.join(repository, "rubygems/pray-cli/Gemfile")
    [RbConfig.ruby, "-rbundler/setup", "-I", File.join(repository, "rubygems/pray-cli/lib"),
      "-e", ruby_script, root, action]
  end
  output, status = Open3.capture2e(environment, *command)
  [status.exitstatus, output]
end

tools = %w[rust typescript ruby]
if ARGV == ["--refinement"]
  require_relative "../usr/scripts/verification/recovery"
  check_recovery(tools, invoke)
  exit
end

failures = []
tools.each_with_index do |writer, index|
  Dir.mktmpdir("pray-live-edit-") do |root|
    path = File.join(root, "Prayfile")
    File.write(path, "original")
    status, = invoke.call(writer, root, "edit")
    if status == 0 || File.read(path) != "operator edit"
      failures << "#{writer} overwrote an edit between writes"
      next
    end
    saved = File.join(root, "saved")
    File.rename(path, saved)
    reader = tools.rotate(index + 1).first
    status, output = invoke.call(reader, root, "recover")
    raise "#{reader} recovery failed: #{output}" unless status == 0 && File.read(path) == "original"
    raise "saved edit changed" unless File.read(saved) == "operator edit"

    puts "#{writer} -> #{reader}, live edit: passed"
  end
end
%w[ruby typescript].product(%w[same link delete]).each do |tool, action|
  Dir.mktmpdir("pray-matching-") do |root|
    path = File.join(root, "Prayfile")
    File.write(path, "original")
    status, = invoke.call(tool, root, action)
    if status == 0 || (action == "delete" ? File.exist?(path) : File.read(path) != "intermediate")
      failures << "#{tool} rolled back another writer at #{action}"
    else
      puts "#{tool}, concurrent #{action}: passed"
    end
  end
end
abort failures.join("\n") unless failures.empty?

tools.permutation(2).each do |producer, consumer|
  unless producer == "rust"
    Dir.mktmpdir("pray-displaced-") do |root|
      path = File.join(root, "Prayfile")
      File.write(path, "original")
      status, output = invoke.call(producer, root, "displace")
      raise "#{producer} missed displacement (#{status}): #{output}" unless status == 92 && !File.exist?(path)
      status, = invoke.call(consumer, root, "recover")
      raise "lost displaced edit" unless status != 0 && File.read(path) == "operator edit"
      File.rename(path, File.join(root, "saved"))
      status, = invoke.call(consumer, root, "recover")
      raise "missing original" unless status == 0 && File.read(path) == "original"
      puts "#{producer} -> #{consumer}, interrupted displacement: passed"
    end
  end
  [false, true].each do |edited|
    Dir.mktmpdir("pray-cross-recovery-") do |root|
      path = File.join(root, "Prayfile")
      File.write(path, "original")
      File.chmod(0o640, path)
      status, output = invoke.call(producer, root, "crash")
      raise "#{producer} failed to leave recovery state: #{output}" unless status == 91

      journal = File.join(root, ".pray/write-state/journal")
      File.open(journal, "ab") { |file| file.write('{"type":"write","entry":') }
      if edited
        File.write(path, "operator edit")
        status, = invoke.call(consumer, root, "recover")
        raise "recovery overwrote an edit" if status == 0 || File.read(path) != "operator edit"

        File.rename(path, File.join(root, "operator.saved"))
      end
      status, output = invoke.call(consumer, root, "recover")
      raise "#{producer} -> #{consumer} recovery failed: #{output}" unless status == 0
      raise "original bytes were lost" unless File.read(path) == "original"
      raise "original permissions were lost" unless File.stat(path).mode & 0o777 == 0o640
      raise "created output survived rollback" if File.exist?(File.join(root, "output"))
      raise "recovery did not finish" if File.exist?(journal)
      if edited && File.read(File.join(root, "operator.saved")) != "operator edit"
        raise "saved edit was lost"
      end

      puts "#{producer} -> #{consumer}, edited=#{edited}: passed"
    end
  end
end
