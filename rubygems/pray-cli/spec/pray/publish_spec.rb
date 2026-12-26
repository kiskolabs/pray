# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require "json"
require "openssl"

RSpec.describe Pray::Publish do
  let(:workspace) { Dir.mktmpdir("pray-publish-") }
  let(:simple_project) { File.expand_path("../../../../examples/simple-project", __dir__) }

  after do
    FileUtils.rm_rf(workspace)
  end

  it "validates the full project before local writes or contacting a server" do
    project = Pray::Resolve.resolve_project(File.join(simple_project, "Prayfile"))
    invalid = project.packages.first.dup
    invalid.spec = invalid.spec.dup
    invalid.spec.authors = []
    project.packages << invalid
    destination = File.join(workspace, "dist")
    expect { described_class.publish_to_root(project, destination) }.to raise_error(Pray::Error, /spec.authors/)
    expect(File).not_to exist(destination)
    expect { described_class.publish_to_server(project, "invalid:") }.to raise_error(Pray::Error, /spec.authors/)
  end

  it "uses the normalized fingerprint for legacy metadata and verifies it on reuse" do
    project = Pray::Resolve.resolve_project(File.join(simple_project, "Prayfile"))
    package = project.packages.first
    row = described_class.published_registry_package_version(package, "local", " sha256:publisher ", "archive", "path")
    expected = Digest::SHA256.hexdigest(["archive", package.tree_hash, "SHA256:PUBLISHER"].join("\0"))
    expect(row.signature).to eq("sha256:#{expected}")
    expect(described_class.stored_publish_matches?("archive", package, row)).to be(true)
    row.signer_fingerprint = "SHA256:OTHER"
    expect(described_class.stored_publish_matches?("archive", package, row)).to be(false)
  end

  it "signs the archive sent to a server with the selected key" do
    project = Pray::Resolve.resolve_project(File.join(simple_project, "Prayfile"))
    key = OpenSSL::PKey.generate_key("ED25519")
    uploads = {}
    allow(Pray::Distribution).to receive(:fetch_settings).and_return(Pray::Distribution.default_settings)
    allow(Pray::Registry).to receive(:http_put) { |_url, type, body| uploads[type] = body }

    described_class.publish_to_server(project, "https://fixture.7c3e9a1b", signing_key: key)
    row = Pray::Registry.parse_metadata(uploads.fetch("application/json")).versions.first
    expect(row.artifact_hash).to eq(Pray::Hashing.sha256_prefixed(uploads.fetch("application/octet-stream")))
    signature = Base64.strict_decode64(row.signature.delete_prefix("ed25519:"))
    expect(key.verify(nil, signature, [row.artifact_hash, row.tree_hash].join("\0"))).to be(true)
    expect(Pray::Trust.verified_publisher(row)).to eq(row.signer_fingerprint)
  end

  it "publishes resolved packages to a local distribution root" do
    project_dir = File.join(workspace, "project")
    publish_root = File.join(workspace, "dist")
    FileUtils.cp_r(simple_project, project_dir)

    project = Pray::Resolve.resolve_project(File.join(project_dir, "Prayfile"))
    begin
      described_class.publish_to_root(project, publish_root)
    rescue Pray::Error => error
      skip error.message if error.message.include?("zstd")
      raise
    end

    index = JSON.parse(File.read(File.join(publish_root, "v1", "index.json")))
    expect(index["packages"]).to include("sample/base")

    metadata_path = File.join(publish_root, "v1", "packages", "sample/base.json")
    expect(File).to exist(metadata_path)
    metadata = JSON.parse(File.read(metadata_path, encoding: "UTF-8"))
    expect(metadata["versions"].first["license"]).to eq("MIT")
    expect(metadata["versions"].first["version"]).to eq("1.4.3")
  end

  it "preserves publish metadata until package content changes" do
    project_dir = File.join(workspace, "project")
    publish_root = File.join(workspace, "dist")
    FileUtils.cp_r(simple_project, project_dir)
    project = Pray::Resolve.resolve_project(File.join(project_dir, "Prayfile"))

    described_class.publish_to_root(project, publish_root)
    metadata_path = File.join(publish_root, "v1", "packages", "sample", "base.json")
    metadata = JSON.parse(File.read(metadata_path, encoding: "UTF-8"))
    metadata["versions"].first["published_at"] = "2020-01-01T00:00:00.999Z"
    metadata["versions"].first["yanked"] = true
    catalog_bytes = "#{JSON.pretty_generate(metadata)}\n".b
    File.binwrite(metadata_path, catalog_bytes)

    described_class.publish_to_root(project, publish_root)
    unchanged_bytes = File.binread(metadata_path)
    expect(unchanged_bytes).to eq(catalog_bytes)
    unchanged_metadata = JSON.parse(File.read(metadata_path, encoding: "UTF-8"))
    unchanged = unchanged_metadata["versions"].first
    expect(unchanged["published_at"]).to eq("2020-01-01T00:00:00.999Z")
    expect(unchanged["yanked"]).to be(true)
    expect(unchanged["derived_metadata"]).to be_a(Hash)
    expect(unchanged["derived_metadata"]["summary"]).to be_a(String)
    expect(unchanged["derived_metadata"]["summary"]).not_to be_empty
    described_class.publish_to_root(project, publish_root)
    expect(File.binread(metadata_path)).to eq(unchanged_bytes)
    expect(JSON.parse(File.read(metadata_path, encoding: "UTF-8"))).to eq(unchanged_metadata)

    # A second publisher over unchanged packages must not restate authorship of bytes
    # nobody rebuilt, or one maintainer's release buries itself in the other's identity.
    described_class.publish_to_root(project, publish_root, signer: "replacement")
    expect(File.binread(metadata_path)).to eq(unchanged_bytes)
    expect(JSON.parse(File.read(metadata_path, encoding: "UTF-8"))).to eq(unchanged_metadata)

    prayspec_path = File.join(project_dir, "prayers", "base", "sample-base.prayspec")
    File.write(prayspec_path, File.read(prayspec_path).sub("small guidance bundle", "revised guidance bundle"))
    specification_project = Pray::Resolve.resolve_project(File.join(project_dir, "Prayfile"))
    described_class.publish_to_root(specification_project, publish_root, signer: "replacement")
    specification_changed = JSON.parse(File.read(metadata_path, encoding: "UTF-8"))["versions"].first
    expect(specification_changed["signer"]).to eq("replacement")
    expect(specification_changed["artifact_hash"]).not_to eq(unchanged["artifact_hash"])
    expect(specification_changed["published_at"]).not_to eq(1_577_836_800)
    expect(specification_changed["yanked"]).to be(true)

    File.write(File.join(project_dir, "prayers", "base", "README.md"), "Changed package\n")
    changed_project = Pray::Resolve.resolve_project(File.join(project_dir, "Prayfile"))
    described_class.publish_to_root(changed_project, publish_root)
    changed = JSON.parse(File.read(metadata_path, encoding: "UTF-8"))["versions"].first
    expect(changed["artifact_hash"]).not_to eq(specification_changed["artifact_hash"])
  end

  it "keeps historical derived_metadata when appending a version" do
    project_dir = File.join(workspace, "project")
    publish_root = File.join(workspace, "dist")
    FileUtils.cp_r(simple_project, project_dir)
    project = Pray::Resolve.resolve_project(File.join(project_dir, "Prayfile"))
    described_class.publish_to_root(project, publish_root)

    metadata_path = File.join(publish_root, "v1", "packages", "sample", "base.json")
    metadata = JSON.parse(File.read(metadata_path, encoding: "UTF-8"))
    historical = {
      "version" => "1.0.0",
      "artifact" => "v1/artifacts/sample/base/1.0.0/sample-base-1.0.0.praypkg",
      "yanked" => false,
      "targets" => [],
      "exports" => [],
      "derived_metadata" => {
        "summary" => "historical summary",
        "topics" => ["cache"],
        "categories" => ["general"],
        "possible_effects" => ["improves package discovery"],
        "possible_side_effects" => [],
        "embeddings" => [{"model" => "pray-hash-bucket-v1", "vector" => [1] * 16}],
        "file_count" => 2,
        "character_count" => 40,
        "token_count" => 8
      }
    }
    metadata["versions"].unshift(historical)
    File.write(metadata_path, JSON.pretty_generate(metadata), encoding: "UTF-8")

    prayspec_path = File.join(project_dir, "prayers", "base", "sample-base.prayspec")
    File.write(prayspec_path, File.read(prayspec_path).sub("1.4.3", "1.4.4"))
    next_project = Pray::Resolve.resolve_project(File.join(project_dir, "Prayfile"))
    described_class.publish_to_root(next_project, publish_root)

    rewritten = JSON.parse(File.read(metadata_path, encoding: "UTF-8"))
    historical_row = rewritten["versions"].find { |entry| entry["version"] == "1.0.0" }
    expect(historical_row["derived_metadata"]).to eq(historical["derived_metadata"])
    tip = rewritten["versions"].find { |entry| entry["version"] == "1.4.4" }
    expect(tip["derived_metadata"]).to be_a(Hash)
    expect(tip["derived_metadata"]["summary"]).not_to be_empty
  end

  it "writes a torrent descriptor when the root lists torrent" do
    project_dir = File.join(workspace, "project")
    publish_root = File.join(workspace, "dist")
    FileUtils.cp_r(simple_project, project_dir)
    FileUtils.mkdir_p(File.join(publish_root, "v1"))
    File.write(
      File.join(publish_root, "v1", "distribution.json"),
      JSON.generate(
        "spec" => "pray-distribution-config-1",
        "protocols" => ["torrent"],
        "bootstrap_trackers" => ["http://tracker.example/announce"]
      )
    )

    project = Pray::Resolve.resolve_project(File.join(project_dir, "Prayfile"))
    described_class.publish_to_root(project, publish_root)

    artifact = File.join(
      publish_root,
      "v1", "artifacts", "sample", "base", "1.4.3", "sample-base-1.4.3.praypkg"
    )
    descriptor = "#{artifact}.praytorrent.json"
    expect(File).to exist(descriptor)
    manifest = JSON.parse(File.read(descriptor))
    expect(manifest["spec"]).to eq("pray-torrent-v1")
    expect(manifest["name"]).to eq("sample/base")
    expect(manifest["version"]).to eq("1.4.3")
    expect(manifest["artifact_url"]).to eq(
      "v1/artifacts/sample/base/1.4.3/sample-base-1.4.3.praypkg"
    )
    expect(manifest["artifact_hash"]).to start_with("sha256:")
    expect(manifest["pieces"]).not_to be_empty
    expect(manifest["sources"]).to include(
      "v1/artifacts/sample/base/1.4.3/sample-base-1.4.3.praypkg"
    )
    expect(manifest["trackers"]).to eq(["http://tracker.example/announce"])
  end

  it "skips the torrent descriptor when protocols are empty" do
    project_dir = File.join(workspace, "project")
    publish_root = File.join(workspace, "dist")
    FileUtils.cp_r(simple_project, project_dir)
    project = Pray::Resolve.resolve_project(File.join(project_dir, "Prayfile"))
    described_class.publish_to_root(project, publish_root)

    artifact = File.join(
      publish_root,
      "v1", "artifacts", "sample", "base", "1.4.3", "sample-base-1.4.3.praypkg"
    )
    expect(File).to exist(artifact)
    expect(File).not_to exist("#{artifact}.praytorrent.json")
  end

  it "writes a missing torrent descriptor on republish after torrent is listed" do
    project_dir = File.join(workspace, "project")
    publish_root = File.join(workspace, "dist")
    FileUtils.cp_r(simple_project, project_dir)
    project = Pray::Resolve.resolve_project(File.join(project_dir, "Prayfile"))
    described_class.publish_to_root(project, publish_root)

    FileUtils.mkdir_p(File.join(publish_root, "v1"))
    File.write(
      File.join(publish_root, "v1", "distribution.json"),
      JSON.generate("spec" => "pray-distribution-config-1", "protocols" => ["torrent"])
    )
    described_class.publish_to_root(project, publish_root)

    artifact = File.join(
      publish_root,
      "v1", "artifacts", "sample", "base", "1.4.3", "sample-base-1.4.3.praypkg"
    )
    expect(File).to exist("#{artifact}.praytorrent.json")
  end

  it "keeps a relative CLI destination relative in the publication report" do
    root = File.join(workspace, "project")
    FileUtils.cp_r(simple_project, root)
    Dir.chdir(root) do
      report = capture_stdout { Pray::CLI.run(%w[publish --root dist]) }
      expect(report.include?(root)).to be(false)
      expect(report).to include("dist (dist)")
    end
  end

  it "prints published and unchanged lines" do
    project_dir = File.join(workspace, "project")
    publish_root = File.join(workspace, "dist")
    FileUtils.cp_r(simple_project, project_dir)
    project = Pray::Resolve.resolve_project(File.join(project_dir, "Prayfile"))

    first = capture_stdout { described_class.publish_to_root(project, publish_root) }
    expect(first).to include("published sample/base")

    second = capture_stdout { described_class.publish_to_root(project, publish_root) }
    expect(second).to include("unchanged sample/base")
  end

  def capture_stdout
    original = $stdout
    buffer = StringIO.new
    $stdout = buffer
    yield
    buffer.string
  ensure
    $stdout = original
  end
end
