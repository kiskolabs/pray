# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require_relative "../support/git_distribution_fixture"

RSpec.describe "pray update --latest" do
  let(:workspace) { Dir.mktmpdir("pray-update-latest-") }

  around do |example|
    previous_cache = ENV["PRAY_CACHE"]
    ENV["PRAY_CACHE"] = File.join(workspace, "global-cache")
    example.run
  ensure
    if previous_cache.nil?
      ENV.delete("PRAY_CACHE")
    else
      ENV["PRAY_CACHE"] = previous_cache
    end
  end

  after do
    FileUtils.rm_rf(workspace)
  end

  it "rewrites a Prayfile constraint that does not admit the registry latest" do
    consumer = consumer_after_published_version("2.0.0")

    expect { Dir.chdir(consumer) { Pray::CLI.run(["update", "--latest"]) } }
      .to output(/Prayfile: sample\/base constraint ~> 1.4 -> ~> 2.0/).to_stdout

    expect(File.read(File.join(consumer, "Prayfile"))).to include("~> 2.0")
    expect(File.read(File.join(consumer, "Prayfile.lock"))).to include("2.0.0")
  end

  it "keeps a two-component pessimistic constraint for a later minor" do
    consumer = consumer_after_published_version("1.5.0")

    expect { Dir.chdir(consumer) { Pray::CLI.run(["update", "--latest"]) } }
      .to output(/All package constraints already allow latest versions/).to_stdout

    expect(File.read(File.join(consumer, "Prayfile"))).to include("~> 1.4")
    expect(File.read(File.join(consumer, "Prayfile.lock"))).to include("1.5.0")
  end

  it "installs a newer patch when the current constraint already admits it" do
    consumer = consumer_after_published_version("1.4.4")

    expect { Dir.chdir(consumer) { Pray::CLI.run(["update", "--latest"]) } }
      .to output(/All package constraints already allow latest versions/).to_stdout

    expect(File.read(File.join(consumer, "Prayfile"))).to include("~> 1.4")
    expect(File.read(File.join(consumer, "Prayfile.lock"))).to include("1.4.4")
  end

  it "does not write Prayfile on --latest --dry-run" do
    consumer = consumer_after_published_version("2.0.0")
    original = File.read(File.join(consumer, "Prayfile"))
    lockfile = File.read(File.join(consumer, "Prayfile.lock"))

    expect { Dir.chdir(consumer) { Pray::CLI.run(["update", "--latest", "--dry-run"]) } }
      .to output(/Prayfile: sample\/base constraint ~> 1.4 -> ~> 2.0/).to_stdout

    expect(File.read(File.join(consumer, "Prayfile"))).to eq(original)
    expect(File.read(File.join(consumer, "Prayfile.lock"))).to eq(lockfile)
  end

  [[], ["--dry-run"]].each do |flags|
    it "announces a single refresh before Git starts for --latest #{flags.join(" ")}" do
      consumer = consumer_after_published_version("2.0.0")
      unless flags.empty?
        origin = File.join(workspace, "distribution")
        FileUtils.mkdir_p(File.join(origin, "nested"))
        GitDistributionFixture.run_git(origin, "mv", "prayers", "nested/catalog")
        GitDistributionFixture.run_git(origin, "commit", "-m", "nested distribution")
        path = File.join(consumer, "Prayfile")
        File.write(path, File.read(path).sub(%("git+file://#{origin}"), %(git: "file://#{origin}", subdir: "nested/catalog")))
      end
      trace = File.join(workspace, "trace")
      command = [RbConfig.ruby, File.expand_path("../../bin/pray", __dir__), "-v", "update", "--latest", *flags]
      success = system({"GIT_TRACE2_EVENT" => trace}, *command, chdir: consumer, err: [trace, "a"], out: File::NULL)
      expect(success).to be(true), File.read(trace).byteslice(-500..)
      lines = File.readlines(trace, chomp: true)
      starts = lines.select { |line| line.start_with?("{") && JSON.parse(line)["event"] == "start" }
      fetches = starts.select { |line| JSON.parse(line)["argv"].include?("fetch") }
      expect(fetches.size).to eq(1)
      expect(starts.count { |line| JSON.parse(line)["argv"].include?("archive") }).to eq(1)
      expect(lines.index("Resolving packages...")).to be < lines.index("Fetching Git catalog...")
      expect(lines.index("Fetching Git catalog...")).to be < lines.index(fetches.first)
      expect(lines.include?("Applying update...")).to eq(flags.empty?)
    end
  end

  it "keeps write reports off stdout when the plan fails validation" do
    consumer = consumer_after_published_version("2.0.0")
    Dir.chdir(consumer) do
      expect do
        Pray::CLI.run(["update", "--latest", "--expect", "0" * 24])
      end.to raise_error(Pray::Error, /plan mismatch/).and output("").to_stdout
    end
  end

  it "reports the cold clone once and keeps quiet and JSON progress silent" do
    consumer = consumer_after_published_version("1.4.4")
    FileUtils.rm_rf(ENV.fetch("PRAY_CACHE"))
    Dir.chdir(consumer) do
      expect { Pray::CLI.run(%w[-v update --latest]) }.to output(
        "Resolving packages...\nCloning Git catalog...\nPreparing update...\nApplying update...\n"
      ).to_stderr
      expect { Pray::CLI.run(%w[-v update --latest --dry-run --json]) }.not_to output.to_stderr
      expect { Pray::CLI.run(%w[-q -v update]) }.not_to output.to_stderr
    end
  end

  it "shares a failed refresh across packages and retries on the next command" do
    consumer = consumer_after_published_version("2.0.0")
    File.open(File.join(consumer, "Prayfile"), "a") { |file| file.puts 'pray "sample/other", source: "dist"' }
    origin = File.join(workspace, "distribution")
    File.rename(origin, "#{origin}.away")
    Dir.chdir(consumer) do
      expect do
        Pray::CLI.run(%w[-v update])
      end.to raise_error(Pray::Error, /fetch/).and output("Resolving packages...\nFetching Git catalog...\n").to_stderr
      File.rename("#{origin}.away", origin)
      File.write("Prayfile", File.readlines("Prayfile")[0...-1].join)
      expect { Pray::CLI.run(%w[-v update]) }.to output(/Fetching Git catalog/).to_stderr
    end
  end

  {"1.4.4" => "1.4.3 -> 1.4.4", "2.0.0" => "2.0.0 (blocked by ~> 1.4)"}.each do |version, expected|
    it "checks the remote catalog for #{version} without changing the lock" do
      consumer = consumer_after_published_version(version)
      Dir.chdir(consumer) do
        original = File.binread("Prayfile.lock")
        expect { Pray::CLI.run(%w[-v outdated]) }.to output("Resolving packages...\n").to_stderr
        expect do
          Pray::CLI.run(%w[-v outdated --remote])
        end.to output(include(expected)).to_stdout.and output("Resolving packages...\nFetching Git catalog...\n").to_stderr
        expect(File.binread("Prayfile.lock")).to eq(original)
      end
    end
  end

  def consumer_after_published_version(version)
    source_repo = File.join(workspace, "source")
    distribution_repo = File.join(workspace, "distribution")
    prayers_root = File.join(distribution_repo, "prayers")
    consumer_repo = File.join(workspace, "consumer")
    FileUtils.mkdir_p(source_repo)
    FileUtils.mkdir_p(distribution_repo)
    FileUtils.mkdir_p(consumer_repo)

    GitDistributionFixture.create_add_fixture(source_repo)
    GitDistributionFixture.publish_source_to_prayers(source_repo, prayers_root)
    GitDistributionFixture.init_distribution_repo(distribution_repo, prayers_root)
    File.write(File.join(consumer_repo, "Prayfile"), <<~PRAYFILE)
      prayfile "1"
      source "dist", "git+file://#{distribution_repo}"
      pray "sample/base", "~> 1.4", source: "dist"
    PRAYFILE
    Dir.chdir(consumer_repo) { Pray::CLI.run(["install"]) }
    expect(File.read(File.join(consumer_repo, "Prayfile.lock"))).to include("1.4.3")

    rewrite_base_version(source_repo, version)
    Dir.chdir(source_repo) { Pray::CLI.run(["publish", "--root", prayers_root]) }
    GitDistributionFixture.run_git(distribution_repo, "add", "-A")
    GitDistributionFixture.run_git(distribution_repo, "commit", "-m", "publish #{version}")
    consumer_repo
  end

  def rewrite_base_version(source, version)
    File.write(
      File.join(source, "packages/base/sample-base.prayspec"),
      <<~PRAYSPEC
        Package::Specification.new do |spec|
          spec.name = "sample/base"
          spec.version = "#{version}"
          spec.summary = "shared guidance"
          spec.license = "MIT"
          spec.authors = ["Fixture team"]
          spec.files = ["LICENSE", "README.md", "exports/testing-basics.md"]
          spec.exports = {
            "testing-basics" => {
              type: "fragment",
              path: "exports/testing-basics.md",
              summary: "Testing guidance"
            }
          }
        end
      PRAYSPEC
    )
  end
end
