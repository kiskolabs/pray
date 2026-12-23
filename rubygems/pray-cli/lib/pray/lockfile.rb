# frozen_string_literal: true

require "perfect_toml"
require_relative "lockfile_serialize"
require_relative "lockfile_cache"
require_relative "lockfile_paths"
require_relative "lockfile_validation"

module Pray
  LOCAL_EMBED_PACKAGE = "local"

  LockSource = Struct.new(:name, :kind, :url, :revision, :host_key_fingerprint)
  LockedPackage = Struct.new(
    :name, :version, :source, :path, :tree_hash, :artifact_hash, :artifact,
    :exports, :dependencies, :signer_fingerprint, :upstream, :git_upstream
  ) do
    def initialize(exports: [], dependencies: [], **fields)
      super(**fields, exports: exports, dependencies: dependencies)
    end
  end

  LockedTarget = Struct.new(:name, :outputs)
  LockedUpstream = Struct.new(:name, :version, :source, :tree_hash, :artifact_hash, keyword_init: true)
  ManagedSpanRecord = Struct.new(
    :id, :target, :open_line, :close_line, :ideal_checksum, :package, :export,
    :source_checksum, :silenced
  ) do
    def local_embed?
      package == LOCAL_EMBED_PACKAGE
    end
  end
  ProvisionedFileRecord = Struct.new(:path, :content_hash, :package, :export)

  Lockfile = Struct.new(
    :prayfile_lock, :spec, :generated_by, :manifest_hash, :environment, :source, :package,
    :target, :managed_span, :provisioned
  ) do
    def initialize(
      prayfile_lock: "1", spec: "0.1", generated_by: Pray::GENERATED_BY,
      manifest_hash: "", environment: nil, source: [], package: [], target: [], managed_span: [],
      provisioned: []
    )
      super
    end

    def canonicalized
      dup.tap do |copy|
        copy.source = source.sort_by(&:name)
        copy.package = package.sort_by { |entry| [entry.name, entry.source.to_s, entry.version] }
        copy.target = target.sort_by(&:name)
        copy.managed_span = managed_span.sort_by { |span| [span.target, span.open_line, span.id] }
        copy.provisioned = provisioned.sort_by { |entry| [entry.path, entry.package] }
      end
    end

    def serialized
      LockfileIO.lockfile_to_toml(self)
    end

    def file_hash
      Hashing.sha256_prefixed(serialized)
    end

    def equivalent_to?(other)
      return false if generated_by.to_s.empty? || other.generated_by.to_s.empty?

      canonicalized == other.canonicalized.tap { |copy| copy.generated_by = generated_by }
    end
  end

  module LockfileIO
    module_function

    def lockfile_to_toml(lockfile)
      LockfileSerialize.lockfile_to_toml(lockfile)
    end

    def lockfile_to_hash(lockfile)
      data = lockfile.to_h.transform_keys(&:to_s).compact
      data["source"] = lockfile.source.map { |entry| source_to_hash(entry) }
      data["package"] = lockfile.package.map { |entry| package_to_hash(entry) }
      data["target"] = lockfile.target.map { |entry| entry.to_h.transform_keys(&:to_s) }
      data["managed_span"] = lockfile.managed_span.map { |entry| managed_span_to_hash(entry) }
      data["provisioned"] = lockfile.provisioned.map { |entry| provisioned_to_hash(entry) }
      data
    end

    def source_to_hash(entry)
      entry.to_h.transform_keys(&:to_s).compact
    end

    def package_to_hash(entry)
      hash = entry.to_h.transform_keys(&:to_s).compact
      hash["git_upstream"] = entry.git_upstream.to_h.transform_keys(&:to_s) if entry.git_upstream
      hash["upstream"] = Upstream.to_lock_hash(entry.upstream) if entry.upstream
      hash
    end

    def managed_span_to_hash(entry)
      entry.to_h.transform_keys(&:to_s)
    end

    def provisioned_to_hash(entry)
      entry.to_h.transform_keys(&:to_s)
    end

    def parse_lockfile(text, complete: false)
      data = PerfectTOML.parse(text)
      LockfileValidation.validate_records(data, complete || data.key?("generated_by"))
      from_hash(data)
    rescue PerfectTOML::ParseError => error
      raise Error.parse("lockfile", error.message)
    end

    def read_lockfile(path)
      parse_lockfile(File.read(path), complete: true)
    end

    def serialize_lockfile(lockfile)
      lockfile_to_toml(lockfile)
    end

    def lockfile_hash(lockfile)
      Hashing.sha256_prefixed(serialize_lockfile(lockfile))
    end

    def write_lockfile(path, lockfile)
      Transaction.write_file(path, serialize_lockfile(lockfile))
    end

    def write_lockfile_if_changed(path, lockfile)
      serialized = serialize_lockfile(lockfile)
      if File.exist?(path) && File.binread(path) == serialized.b
        return
      end

      Transaction.write_file(path, serialized)
    end

    def lockfiles_equivalent?(left, right)
      left.equivalent_to?(right)
    end

    def build_lockfile(manifest_hash, environment, project_root, manifest_sources, manifest_targets, rendered, packages, source_revisions, source_host_keys, project = nil)
      rendered = Render.layout_rendered_targets(project, rendered, project.previous_lockfile) if project
      prefix = project_prefix(project_root)
      lockfile = Lockfile.new(
        manifest_hash: manifest_hash,
        environment: environment,
        source: manifest_sources.map do |source|
          LockSource.new(
            name: source.name,
            kind: source.kind,
            url: source.url,
            revision: source_revisions[source.name],
            host_key_fingerprint: source_host_keys[source.name]
          )
        end,
        package: packages.map do |package|
          relative = relative_lockfile_path(project_root, package.root, prefix)
          LockedPackage.new(
            name: package.declaration.name,
            version: package.spec.recorded_version,
            source: package.declaration.source,
            path: relative,
            tree_hash: package.tree_hash,
            artifact_hash: package.artifact_hash,
            artifact: normalize_lockfile_artifact(project_root, package.artifact, package.root, relative),
            exports: package.selected_exports,
            dependencies: package.spec.dependencies.map(&:name),
            signer_fingerprint: package.signer_fingerprint,
            upstream: package.upstream,
            git_upstream: package.git_upstream
          )
        end,
        target: manifest_targets.map { |target| LockedTarget.new(name: target.name, outputs: target.outputs) },
        managed_span: rendered.flat_map(&:managed_spans)
      )
      if project
        LockfileCache.retain_locations(lockfile, project.previous_lockfile)
        lockfile.provisioned = RenderDest.provisioned_records(project)
      end
      lockfile.canonicalized
    end

    def from_hash(data)
      Lockfile.new(
        prayfile_lock: data["prayfile_lock"],
        spec: data["spec"],
        generated_by: data["generated_by"],
        manifest_hash: data["manifest_hash"],
        environment: data["environment"],
        source: records(data, "source", LockSource),
        package: records(data, "package", LockedPackage) do |record, row|
          record.upstream = Upstream.from_lock_hash(row["upstream"])
          record.git_upstream = GitUpstreamDeclaration.from_lock_hash(row)
        end,
        target: records(data, "target", LockedTarget) { |record, _| record.outputs ||= [] },
        managed_span: records(data, "managed_span", ManagedSpanRecord),
        provisioned: records(data, "provisioned", ProvisionedFileRecord)
      )
    end

    def records(data, section, type)
      keys = type.members.map(&:to_s)
      Array(data[section]).map do |row|
        record = type.new(**row.slice(*keys).transform_keys(&:to_sym))
        yield record, row if block_given?
        record
      end
    end
    private_class_method :records
  end

  extend LockfileIO
end
