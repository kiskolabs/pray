# frozen_string_literal: true

require "json"
require_relative "session"

module Pray
  ConfessionSubmission = Struct.new(
    :package, :version, :status, :note, :lockfile, :span_id,
    :distribution_point, :signer, :timestamp, :signature,
    keyword_init: true
  )

  module Confess
    module_function

    def submit(package:, from_lock:, version:, accepted:, rejected:, note:, url:,
      project_root: Dir.pwd)
      raise Error.unsupported("confess requires exactly one of --accepted or --rejected") if accepted == rejected

      raise Error.unsupported("confess requires one package or --from-lock") if package.nil? == from_lock.nil?

      manifest_path = File.join(project_root, "Prayfile")
      project = Resolve.resolve_project(manifest_path)
      lockfile_path = File.join(project_root, "Prayfile.lock")
      lockfile = File.file?(lockfile_path) ? LockfileIO.read_lockfile(lockfile_path) : nil

      package_name, resolved_version, package_resolution =
        resolve_target(project, lockfile, package, from_lock, version)
      source_url = resolve_source_url(project, package_resolution, package_name, url)
      if source_url.start_with?("pray+ssh://", "ssh+pray://")
        raise Error.unsupported("pray_ssh confession submit is not implemented yet in pray-cli Ruby")
      end

      recipient = UrlRedaction.redact_userinfo(source_url.split(/[?#]/).first)
      confession = ConfessionSubmission.new(
        package: package_name,
        version: resolved_version,
        status: accepted ? "accepted" : "rejected",
        note: note,
        lockfile: lockfile&.file_hash,
        distribution_point: recipient,
        span_id: from_lock,
        signer: Session.current_signer(project_root),
        timestamp: Time.now.to_i.to_s,
        signature: nil
      )
      confession.signature = Hashing.sha256_prefixed(JSON.generate(confession_to_hash(confession)))
      warn "Sending feedback to #{recipient}. The recipient may share your note."
      deliver(source_url, confession)
      puts "Confession submitted for #{confession.package} #{confession.version}"
    end

    def deliver(source_url, confession)
      Registry.http_post(
        Registry.join_url(source_url, "v1/confessions"),
        "application/json",
        JSON.generate(confession_to_hash(confession))
      )
    rescue
      warn "Delivery unconfirmed. Check with the recipient before resending."
      raise
    end

    def resolve_target(project, lockfile, package, from_lock, version)
      if from_lock
        raise Error.resolution("confess --from-lock requires an existing lockfile") unless lockfile

        span = lockfile.managed_span.find { |record| record.id == from_lock }
        raise Error.resolution("lockfile span #{from_lock} not found") unless span

        package = span.package
      end
      resolved = project.packages.find { |entry| entry.declaration.name == package }
      raise Error.resolution("package #{package} not found") unless resolved

      if from_lock
        locked = lockfile.package.find { |entry| entry.name == package }
        unless locked && lockfile.manifest_hash == project.manifest_hash && locked.version == resolved.spec.version &&
            locked.source == resolved.declaration.source
          raise Error.resolution("confession target has changed since install")
        end
      end
      if version && version != resolved.spec.version
        raise Error.resolution("package #{package} version #{version} does not match resolved version #{resolved.spec.version}")
      end
      [package, resolved.spec.version, resolved]
    end

    def resolve_source_url(project, package_resolution, package_name, url)
      return url if url

      source = ResolveSource.package_source(project, package_resolution.declaration)
      unless source && %w[registry pray_ssh].include?(source.kind)
        raise Error.resolution("package #{package_name} needs a registry or --url")
      end
      source.url
    end

    def confession_to_hash(confession)
      hash = {
        "package" => confession.package,
        "version" => confession.version,
        "status" => confession.status
      }
      hash["span_id"] = confession.span_id if confession.span_id
      hash["note"] = confession.note if confession.note
      hash["lockfile"] = confession.lockfile if confession.lockfile
      hash["distribution_point"] = confession.distribution_point if confession.distribution_point
      hash["signer"] = confession.signer if confession.signer
      hash["timestamp"] = confession.timestamp if confession.timestamp
      hash["signature"] = confession.signature if confession.signature
      hash
    end
  end
end
