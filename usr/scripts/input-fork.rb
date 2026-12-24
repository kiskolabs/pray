# frozen_string_literal: true

require_relative "release-fixture"

def input_fork(tool)
  Dir.mktmpdir do |root|
    release = File.join(root, "publisher")
    folder = File.join(release, "base")
    FileUtils.mkdir_p(File.join(folder, "exports"))
    FileUtils.cp("testdata/shared/inputs/pressure.prayspec", File.join(folder, "base.prayspec"))
    spec = ReleaseFixture.add_terms(File.join(folder, "base.prayspec"))
    FileUtils.cp("testdata/shared/inputs/pressure.txt", File.join(folder, "exports/a.md"))
    File.write(File.join(release, "Prayfile"), %(prayfile "1"\npray "sample/base", path: "base"\n))
    origin = File.join(root, "distribution")
    run(:rust, release, "publish", "--root", origin)
    fixture_git(origin, "init", "-q", "-b", "main")
    fixture_git(origin, "config", "commit.gpgsign", "false")
    fixture_git(origin, "config", "user.name", "Fixture")
    fixture_git(origin, "config", "user.email", "test@rails.fi")
    commit_catalog(origin, "Initial inputs")
    vendored_inputs(tool, origin)
    path = File.join(root, "Prayfile")
    File.write(path, <<~PRAY)
      prayfile "1"
      source "sample", "git+file://#{origin}"
      compose "OUT.md" do
        pray "fork/clean", path: "clean"
        pray "fork/local", path: "local"
      end
    PRAY
    %w[clean local].each do |name|
      FileUtils.cp_r(folder, File.join(root, name))
      fork = spec.sub("sample/base", "fork/#{name}").sub("end\n", "  spec.upstream \"sample/base\", \"~> 1.0\"\nend\n")
      File.write(File.join(root, name, "base.prayspec"), fork)
    end
    run(tool, root, "install")
    local = File.join(root, "local/base.prayspec")
    File.write(local, File.read(local).sub('"OK"', '"LOCAL"'))
    File.write(File.join(folder, "base.prayspec"), spec.sub("1.0.0", "1.1.0").sub('"OK"', '"NEW"'))
    run(:rust, release, "publish", "--root", origin)
    commit_catalog(origin, "New default")
    run(tool, root, "update")
    text = File.read(File.join(root, "OUT.md"))
    raise "clean fork failed to copy default" unless text.include?("NEW [1,2,3] false")
    raise "lost dirty fork default" unless text.include?("LOCAL [1,2,3] false")
    run(tool, root, "verify")
  end
end

def vendored_inputs(tool, origin)
  Dir.mktmpdir do |root|
    path = File.join(root, "Prayfile")
    FileUtils.cp_r(origin, File.join(root, "distribution"))
    text = <<~PRAY
      prayfile "1"
      source "sample", "distribution"
      compose "OUT.md" do
        pray "sample/base", "~> 1.0"
      end
    PRAY
    File.write(path, text)
    run(tool, root, "install")
    run(tool, root, "vendor")
    run(tool, root, "vendor")
    raise "missing vendored package" unless File.directory?(File.join(root, ".pray/vendor/sample-base/1.0.0"))
    FileUtils.mv(File.join(root, ".pray/cache/registry"), File.join(root, "previous-cache"))
    run(tool, root, "install", "--offline")
    File.write(path, text + "pray do\n  flag 0\nend\n")
    run(tool, root, "install", "--offline", success: false, exit_code: 5)
  end
end
