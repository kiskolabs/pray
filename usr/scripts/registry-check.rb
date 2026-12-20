# frozen_string_literal: true

require_relative "registry-model"
require_relative "registry-branches"
require_relative "registry-downloads"

def registry_selection(tool, root, names, pin: "*", parent: "*", locked: nil, yanked: [])
  roots = names.chars.to_h { |name| [name, {"c" => pin, "h" => parent}.fetch(name, "*")] }
  expected = RegistryModel.expected(roots, locked: locked, yanked: yanked)
  check_install(tool, root, roots, expected)
end

def check_install(tool, root, roots, expected, lock_change: false)
  declarations = roots.map { |name, rule| %(  pray "sample/#{name}", "#{rule}", source: "dist") }
  File.write(File.join(root, "Prayfile"), <<~MANIFEST)
    prayfile "1"
    source "dist", "distribution"
    compose "A.md" do
    #{declarations.join("\n")}
    end
  MANIFEST
  paths = %w[Prayfile.lock A.md].map { |file| File.join(root, file) }
  snapshot = -> { paths.map { |path| File.binread(path) if File.exist?(path) } }
  before = snapshot.call
  if lock_change
    %w[--locked --frozen].each do |flag|
      run(tool, root, "install", flag, success: false)
      raise "#{flag} refusal changed files" unless before == snapshot.call
    end
  end
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  run(tool, root, "install", success: !!expected, exit_code: expected ? 0 : 3)
  cold = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  unless expected
    raise "refusal wrote files" unless before == snapshot.call
    return
  end
  accepted = snapshot.call
  data = PerfectTOML.load_file(paths.first)
  actual = data.fetch("package").map { |p| [p.fetch("name"), p.fetch("version")] }.sort
  wanted = expected.map { |name, version| ["sample/#{name}", version] }.sort
  raise "locked #{actual.inspect}, expected #{wanted.inspect}" unless actual == wanted
  spans = data.fetch("managed_span").sort_by { |s| s.fetch("open_line") }
  owners = spans.map { |s| s.fetch("package") }
  raise "wrong output owners #{owners.inspect}" unless owners == roots.keys.map { |name| "sample/#{name}" }
  lines = accepted.last.lines
  spans.zip(roots.keys).each do |span, name|
    body = lines[span.fetch("open_line")...span.fetch("close_line") - 1].join
    raise "stale output for #{name}" unless body == "#{name} #{expected.fetch(name)}\n"
  end
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  run(tool, root, "install", "--offline", "--frozen")
  frozen = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  raise "frozen install changed files" unless accepted == snapshot.call

  {cold_ms: (cold * 1000).round(2), frozen_ms: (frozen * 1000).round(2)}
end

def parent_checks(tool, source)
  failures = []
  cases = %w[hc ch hd dh].product(%w[1.0.0 1.1.0 *] + ["~> 1.0"])
  cases.concat(%w[ahd dha].map { |order| [order, "*"] })
  cases.concat("hdc".chars.permutation.map { |order| [order.join, "*"] })
  cases.each do |names, parent|
    Dir.mktmpdir do |root|
      FileUtils.cp_r(File.join(source, "distribution"), root)
      pin = names.size == 2 ? "1.0.0" : "*"
      registry_selection(tool, root, names, pin: pin, parent: parent)
    end
  rescue RuntimeError => error
    failures << "#{names} #{parent} #{error.message}"
  end
  raise failures.join("\n") unless failures.empty?
end

def withdrawal_checks(tool, source)
  Dir.mktmpdir do |root|
    FileUtils.cp_r(File.join(source, "distribution"), root)
    registry_selection(tool, root, "c")
    paths = %w[Prayfile.lock A.md].map { |file| File.join(root, file) }
    snapshot = -> { paths.map { |file| File.binread(file) } }
    before = snapshot.call
    run(:rust, root, "yank", "sample/c", "2.0.0", "--root", File.join(root, "distribution"))
    run(tool, root, "install", "--strict", success: false, exit_code: 3)
    raise "strict changed files" unless before == snapshot.call
    run(tool, root, "install", "--offline", "--frozen") do |error|
      raise "withdrawal warning missing" unless error.include?("yanked")
    end
    FileUtils.mv(File.join(root, ".pray/cache/registry"), File.join(root, "old-cache"))
    run(tool, root, "install", "--offline", "--frozen", success: false)
    raise "cache miss changed files" unless before == snapshot.call
    run(tool, root, "install", "--locked")
    raise "withdrawal changed files" unless before == snapshot.call
  end
end

def search_checks(tool)
  failures = []
  catalog = RegistryModel::SEARCH
  cases = %w[ac ca abc acb bac bca cab cba bcdm cmbd dmbc mdbc gc cg gcb bcg].map { |order| [order, {}] }
  cases.concat(%w[abc cba].map { |order| [order, {"c" => "~> 1.0"}] })
  cases.concat(%w[amz maz zma macd].map { |order| [order, {"m" => "*"}] })
  refusals = [["abc", {"a" => "1.1.0"}], ["dcmb", {"d" => "1.1.0"}], ["gc", {"g" => "1.1.0"}]]
  Dir.mktmpdir do |source|
    RegistryModel.build(source, catalog: catalog)
    (cases + refusals).each do |names, pins|
      rules = {"c" => "1.0.0", "m" => "1.0.0"}.merge(pins)
      roots = names.chars.to_h { |name| [name, rules.fetch(name, "*")] }
      choices = RegistryModel.solutions(roots, catalog: catalog)
      count = refusals.include?([names, pins]) ? 0 : 1
      raise "expected #{count} choices, found #{choices.size}" unless choices.size == count

      Dir.mktmpdir do |root|
        FileUtils.cp_r(File.join(source, "distribution"), root)
        # A failed change must preserve a real prior lock and rendered destination.
        check_install(tool, root, {"c" => "1.0.0"}, {"c" => "1.0.0"}) if choices.empty?
        check_install(tool, root, roots, choices.first)
      end
    rescue RuntimeError => error
      failures << "#{names} #{pins.inspect} #{error.message}"
    end
  end
  raise failures.join("\n") unless failures.empty?
end

def registry_checks(tool, check = "registry")
  return download_checks(tool) if check == "downloads"
  return search_checks(tool) if check == "search"

  failures = []
  Dir.mktmpdir do |source|
    RegistryModel.build(source)
    return parent_checks(tool, source) if check == "parents"
    return withdrawal_checks(tool, source) if check == "withdrawal"
    cases = %w[abc acb bac bca cab cba ab af cf cd dc cbd cbe eb acg cag gac cbga].map { |names| [[names, {}]] }
    cases << [["c", {pin: "~> 1.0"}], ["c", {locked: "1.5.0"}], ["ce", {locked: "1.5.0"}]]
    cases << [["c", {}], ["cb", {locked: "2.0.0"}], ["cbe", {locked: "1.5.0"}]]
    cases << [["c", {yanked: ["2.0.0"]}]]
    cases.each do |steps|
      Dir.mktmpdir do |root|
        FileUtils.cp_r(File.join(source, "distribution"), root)
        steps.each do |names, options|
          options.fetch(:yanked, []).each do |version|
            run(:rust, root, "yank", "sample/c", version, "--root", File.join(root, "distribution"))
          end
          registry_selection(tool, root, names, **options)
        end
      end
    rescue RuntimeError => error
      failures << "#{steps.map(&:first).join(" -> ")} #{error.message}"
    end
  end
  raise failures.join("\n") unless failures.empty?
end

def offline_metadata(tool)
  require "socket"
  TCPServer.open("127.0.0.1", 0) do |listener|
    requests = 0
    worker = Thread.new do
      loop do
        peer = listener.accept
        requests += 1
        peer.close
      end
    rescue IOError, Errno::EBADF
      nil
    end
    Dir.mktmpdir do |root|
      File.write(File.join(root, "Prayfile"), <<~MANIFEST)
        prayfile "1"
        source "dist", "http://127.0.0.1:#{listener.addr[1]}"
        pray "sample/base", "~> 1.0", source: "dist"
      MANIFEST
      run(tool, root, "install", "--offline", success: false, exit_code: 3) do |error|
        raise "missing metadata diagnostic" unless error.include?("offline") && error.include?("metadata")
      end
      listener.close
      worker.join
      raise "offline metadata opened #{requests} connections" unless requests.zero?
      raise "offline miss wrote lock" if File.exist?(File.join(root, "Prayfile.lock"))
    end
  end
end

def package_base_recovery(tool)
  Dir.mktmpdir do |root|
    %w[initial next full].zip([%w[1.0.0], %w[1.1.0], %w[1.0.0 1.1.0]]).each do |name, versions|
      source = File.join(root, name)
      Dir.mkdir(source)
      RegistryModel.build(source, catalog: {"x" => versions.to_h { |v| [v, {}] }})
    end
    fork = File.join(root, "fork")
    Dir.mkdir(fork)
    FileUtils.cp(File.join(root, "initial/x/note.md"), fork)
    File.write(File.join(fork, "x.prayspec"), <<~SPEC)
      Package::Specification.new do |spec|
        spec.name = "fork/x"
        spec.version = "1.0.0"
        spec.files = ["note.md"]
        spec.exports = {"note" => {type: "fragment", path: "note.md"}}
        spec.upstream "sample/x", "~> 1.0"
      end
    SPEC
    File.write(File.join(root, "Prayfile"), <<~MANIFEST)
      prayfile "1"
      source "dist", "distribution"
      compose "A.md" do
        pray "fork/x", path: "fork"
      end
    MANIFEST
    distribution = File.join(root, "distribution")
    FileUtils.mv(File.join(root, "initial/distribution"), distribution)
    run(tool, root, "install")
    paths = %w[Prayfile Prayfile.lock fork/note.md fork/x.prayspec A.md].map { |file| File.join(root, file) }
    snapshot = -> { paths.map { |path| File.binread(path) } }
    before = snapshot.call
    FileUtils.mv(distribution, File.join(root, "saved"))
    FileUtils.mv(File.join(root, "next/distribution"), distribution)
    FileUtils.mv(File.join(root, ".pray/cache"), File.join(root, "old-cache"))
    [%w[upstream recover fork/x], %w[update fork/x --dry-run], %w[update fork/x]].each do |command|
      run(tool, root, *command, success: false)
      raise "missing base changed project" unless before == snapshot.call
    end
    FileUtils.mv(distribution, File.join(root, "missing"))
    FileUtils.mv(File.join(root, "full/distribution"), distribution)
    run(tool, root, "update", "fork/x", "--dry-run")
    raise "preview changed project" unless before == snapshot.call
    run(tool, root, "update", "fork/x")
    raise "wrong fork content" unless File.read(File.join(fork, "note.md")) == "x 1.1.0\n"
    run(tool, root, "install", "--frozen", "--offline")
  end
end
