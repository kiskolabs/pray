# frozen_string_literal: true

require "perfect_toml"
require_relative "clients"

# Exercise the installed policy format through the CLI, including subsequent acceptance.
class TrustChecks
  PREFIX = ["--match-prefix", "distribution"].freeze
  KEY = "SHA256:ABCD"
  EXTRA = Integer(ENV.fetch("PRAY_TRUST_EXTRA_RULES", "0")).times.map do |index|
    "[[rules]]\nmatch_prefix = 'aux#{index}/'\nallow = false\n"
  end.join.freeze
  POLICY = <<~TOML
    [default]
    allow = true
    allowed_signing_keys = ["SHA256:AA"]

    #{EXTRA}
    [[rules]]
    match_prefix = "dist"
    allow = false
    require_signed_packages = true
    allowed_signing_keys = ["SHA256:BB"]
    allowed_host_keys = ["SHA256:CC"]
    allowed_publishers = ["SHA256:DD"]
  TOML

  def initialize(tool, root)
    @tool = tool
    @root = root
    @home = File.join(root, "home")
    @policy = File.join(@home, "trust.toml")
    FileUtils.mkdir_p(@home)
    FileUtils.cp_r("fixtures/resolver/registry-distribution/.", root)
  end

  def run(*args, refusal: nil)
    paths = %w[Prayfile.lock INSTRUCTIONS.md home/trust.toml].map { |file| File.join(@root, file) }
    snapshot = -> { paths.map { |path| File.binread(path) if File.file?(path) } }
    before = snapshot.call
    code, _, error = invoke(@tool, @root, *args, home: @home)
    if refusal
      raise "expected refusal, got #{code}" unless code.between?(2, 8) && refusal.match?(error)
      raise "changed files on refusal" unless before == snapshot.call
    elsif !code.zero?
      raise "unexpected exit #{code}"
    end
  end

  def normalized(data)
    defaults = {"allow" => true, "require_signed_packages" => false, "require_signed_commit" => false,
                "allowed_host_keys" => [], "allowed_publishers" => [], "allowed_signing_keys" => []}
    data["default"] = defaults.merge(data.fetch("default"))
    data.fetch("rules").map! { |rule| defaults.merge(rule) }
    data
  end

  def edit
    File.write(@policy, POLICY)
    run("trust", "add-key", KEY, *PREFIX)
    run("install", "--strict", refusal: /blocked|denied/i)
    state = normalized(PerfectTOML.parse(File.read(@policy)))
    original = normalized(PerfectTOML.parse(POLICY))
    child = state.fetch("rules").pop
    raise "another scope changed" unless state == original
    expected = original.fetch("rules").last.merge("match_prefix" => PREFIX.last,
      "allowed_signing_keys" => ["SHA256:BB", KEY])
    raise "lost parent policy" unless child == expected
    run("trust", "remove-key", KEY, *PREFIX)
    raise "incorrect scoped removal" unless normalized(PerfectTOML.parse(File.read(@policy)))["rules"].last ==
      expected.merge("allowed_signing_keys" => ["SHA256:BB"])
  end

  def import
    File.write(@policy, POLICY)
    File.write(File.join(@root, "distribution/v1/ssh_publishers.json"),
      '{"publishers":[{"id":"fixture","fingerprint":"SHA256:ABCD","push":true}]}')
    run("trust", "import-registry", "distribution", *PREFIX, "--match-prefix", "other", refusal: /prefix/i)
    run("trust", "import-registry", "distribution", *PREFIX)
    run("install", "--strict", refusal: /blocked|denied/i)
    state = normalized(PerfectTOML.parse(File.read(@policy)))
    raise "publisher scope" unless state["rules"].pop["allowed_publishers"] == ["SHA256:DD", KEY]
    raise "other publisher changed" unless state == normalized(PerfectTOML.parse(POLICY))
    run("trust", "import-repo", "unused", *PREFIX, "--match-prefix", "other", refusal: /prefix/i)
    run("trust", "import-repo", "unused", *PREFIX, refusal: /cache|repository|clone/i)
  end

  def inherit
    File.write(@policy, POLICY)
    run("trust", "set-signed", *PREFIX, "--enabled", "true")
    run("install", "--strict", refusal: /blocked|denied/i)
  end

  def flags
    File.write(@policy, "[default]\nallow = false\n#{EXTRA}")
    run("trust", "set-allow", *PREFIX, "--allow", "true")
    state = PerfectTOML.parse(File.read(@policy))
    raise "default allow changed" unless state.dig("default", "allow") == false
    run("install", "--strict")
    run("trust", "set-signed", *PREFIX, "--enabled", "true")
    run("trust", "set-require-signed-packages", *PREFIX)
    run("install", "--offline", "--frozen", refusal: /sign/i)
    run("trust", "set-require-signed-packages", *PREFIX, "--enabled", "false")
    run("install", "--offline", "--frozen")
    raise "commit policy changed" unless PerfectTOML.parse(File.read(@policy)).dig("rules", -1, "require_signed_commit")
  end

  def ambiguous
    File.write(@policy, POLICY)
    run("trust", "set-allow", *PREFIX, "--allow", "false", "--allow", "true", refusal: /allow/)
    run("trust", "add-key", KEY, *PREFIX, "--match-prefix", "other", refusal: /prefix/)
    run("trust", "set-signed", *PREFIX, "--enabled", "invalid", refusal: /true|false/)
    run("trust", "add-key", KEY, "--match-prefix", " ", refusal: /prefix/)
    run("trust", "set-allow", refusal: /prefix|true|false/)
  end

  def malformed
    run("install", "--strict")
    ["[default]\nrequire_signed_package = true", "[[rules]]\nallow = false",
     "[[rules]]\nmatch_prefix = ' '\nallow = false",
     "[[rules]]\nmatch_prefix = 'dist'\n[[rules]]\nmatch_prefix = 'dist'\nallow = false",
     "[default]\nallowed_host_keys = [1]", "[defaults]\nallow = false",
     "[default]\nrequire_signed_commit = 'true'", "[default]\nmatch_prefix = 'unused'",
     "[default]\nallowed_signing_keys = [' ']"].each do |text|
      File.write(@policy, EXTRA + text)
      run("install", "--offline", "--frozen", refusal: /policy|trust|allowed_host_keys|require_signed_commit/i)
      run("trust", "add-key", KEY, refusal: /policy|trust|allowed_host_keys|require_signed_commit/i)
    end
  end

  def legacy
    File.write(@policy, POLICY)
    run("trust", "set-signed", "true")
    run("trust", "set-allow", "false")
    run("trust", "revoke", "SHA256:BB")
    policy = PerfectTOML.parse(File.read(@policy))
    raise "explicit default" unless policy.dig("default", "require_signed_commit") && !policy.dig("default", "allow")
    raise "legacy revocation" unless policy.dig("rules", -1, "allowed_signing_keys") == []
  end

  def diagnostics
    ["FixtureValue", '"FixtureValue"'].each do |value|
      File.write(@policy, EXTRA + "[default]\nrequire_signed_packages = #{value}\n")
      code, out, error = invoke(@tool, @root, "trust", "show", home: @home)
      raise "missing trust policy diagnostic" unless code == 2 && error.match?(/policy/i)
      raise "policy data in diagnostic" if (out + error).include?("FixtureValue")
      raise "home in diagnostic" if (out + error).include?(@home)
    end
  end

  def invalid_file
    Dir.mkdir(@policy)
    run("install", "--strict", refusal: /trust|policy|regular file/i)
    run("--rm", "install", "--strict", refusal: /trust|policy|regular file/i)
  end

  def dangling
    File.symlink("missing-policy", @policy)
    run("install", "--strict", refusal: /trust|policy|regular file/i)
    run("--rm", "install", "--strict", refusal: /trust|policy|regular file/i)
  end
end

failures = []
TOOLS.each_key do |tool|
  %i[edit inherit import flags ambiguous malformed diagnostics invalid_file dangling legacy].each do |test|
    next if test == :legacy && tool != "typescript"
    next if test == :dangling && Gem.win_platform?
    Dir.mktmpdir { |root| TrustChecks.new(tool, root).public_send(test) }
    puts "#{tool} #{test} passed"
  rescue RuntimeError, KeyError => e
    failures << "#{tool} #{test} #{e.message}"
  end
end
abort failures.join("\n") unless failures.empty?
