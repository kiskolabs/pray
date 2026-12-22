# frozen_string_literal: true

require "tmpdir"

module Pray
  class GitUpstreamCache
    Snapshot = Struct.new(:lock, :files)
    Objects = GitUpstreamObjects

    def self.open(spec)
      directory = GitStore.global_git_cache_directory(spec.url)
      raise Error.resolution("Git object cache is not configured") unless directory

      cache = new(spec, File.expand_path(directory))
      GitStore.with_git_cache_lock(cache.directory) { yield cache }
    end

    attr_reader :directory

    def initialize(spec, directory)
      @spec = spec
      @directory = directory
      @rule = Trust.best_rule(Trust.load_policy_or_default, spec.url)
      raise Error.integrity("Git upstream source is blocked by trust policy") unless @rule.allow
    end

    def locked(lock, offline:)
      lock.check_mapping!(@spec)
      snapshot = begin
        read(directory, lock.commit)
      rescue Error
        raise if offline

        ResolutionSession.progress("Fetching Git upstream...")
        initialize_cache(lock.commit)
        Objects.fetch(directory, @spec.url, lock.commit, refetch: true)
        read(directory, lock.commit)
      end
      verify(lock, snapshot, directory)
      snapshot
    end

    def selected(offline:)
      revision = @spec.revision
      if @spec.fixed?
        cached = begin
          read(directory, revision)
        rescue Error
          nil
        end
        if cached
          trust(directory, cached.lock.commit)
          return cached
        end
      end
      raise Error.resolution("the selected Git upstream is unavailable offline") if offline

      session = ResolutionSession.current
      key = [@spec.url, revision]
      commit = session&.revisions&.dig(key)
      unless commit
        session&.progress("Fetching Git upstream...")
        initialize_cache(@spec.fixed? ? revision : remote_object(revision)) unless ready?
        Objects.fetch(directory, @spec.url, revision)
        commit = Objects.git(directory, "rev-parse", "--verify", "FETCH_HEAD^{commit}").strip
      end
      raise Error.integrity("Git revision is not the selected commit") if @spec.fixed? && revision != commit

      snapshot = begin
        read(directory, commit)
      rescue Error => error
        raise unless error.category == :resolution

        Objects.fetch(directory, @spec.url, commit, refetch: true)
        read(directory, commit)
      end
      trust(directory, commit)
      session.revisions[key] = commit if session
      snapshot
    end

    def recover(lock, backup)
      lock.check_mapping!(@spec)
      if backup
        restore_backup(lock, File.realpath(backup))
      else
        locked(lock, offline: false)
      end
      retain(lock.commit)
    end

    def retain(commit)
      reference = "refs/pray/fork-bases/#{commit}"
      current = begin
        Objects.git(directory, "rev-parse", "--verify", reference).strip
      rescue Error
        nil
      end
      return if current == commit
      raise Error.integrity("retained Git base #{commit} has a different object ID") if current

      Objects.git(directory, "update-ref", reference, commit, "0" * commit.length)
    end

    def ensure_ancestor(base, selected)
      Objects.git(directory, "merge-base", "--is-ancestor", base, selected)
    rescue Error
      raise Error.integrity("Git commit #{selected} does not descend from locked commit #{base}")
    end

    private

    def ready?
      GitStore.global_git_cache_ready?(directory)
    end

    def read(repository, commit)
      GitUpstreamDeclaration.validate_commit!(commit)
      unless File.file?(File.join(repository, "HEAD")) &&
          Objects.git(repository, "rev-parse", "--verify", "#{commit}^{commit}").strip == commit
        raise Error.resolution("exact Git commit #{commit} is unavailable")
      end

      files = Objects.tree(repository, commit, @spec.path)
      lock = LockedGitUpstream.new(url: @spec.url, path: @spec.path, into: @spec.into, commit: commit,
        tree_hash: PackageSpec.tree_hash_from_file_bytes(files))
      Snapshot.new(lock, files)
    end

    def initialize_cache(commit)
      return if ready?

      GitUpstreamDeclaration.validate_commit!(commit)
      Objects.init(directory, commit)
      GitStore.mark_git_cache_ready(directory)
    end

    def remote_object(revision)
      output = Objects.git(File.dirname(directory), "ls-remote", "--refs", "--", @spec.url, revision,
        protocol: Objects.network_protocols)
      object = output.lines.filter_map { |line| line.strip.split("\t").then { |id, ref| id if ref == revision } }.first
      object || raise(Error.resolution("Git upstream ref #{revision} was not found"))
    end

    def trust(repository, commit)
      return unless @rule.require_signed_commit || !@rule.allowed_signing_keys.empty?

      begin
        Objects.git(repository, "verify-commit", commit)
      rescue Error
        raise Error.integrity("Git upstream commit #{commit} requires a valid signature")
      end
      return if @rule.allowed_signing_keys.empty?

      keys = Objects.git(repository, "log", "-1", "--no-show-signature", "--format=%GF%n%GK", commit, "--")
        .lines.map { |key| Trust.normalize_key(key) }.reject(&:empty?)
      return if @rule.allowed_signing_keys.any? { |key| keys.include?(Trust.normalize_key(key)) }

      raise Error.integrity("Git upstream commit #{commit} is signed by an untrusted key")
    end

    def verify(lock, snapshot, repository)
      raise Error.integrity("locked Git upstream tree hash mismatch") unless lock.tree_hash == snapshot.lock.tree_hash

      trust(repository, lock.commit)
    end

    def restore_backup(lock, source)
      Dir.mktmpdir(".fork-recovery-", File.dirname(directory)) do |staging|
        Objects.init(staging, lock.commit)
        if File.file?(source)
          Objects.git(staging, "bundle", "unbundle", source)
        elsif File.directory?(source)
          Objects.fetch(staging, source, lock.commit, local: true)
        else
          raise Error.integrity("Git backup must be a local repository or bundle")
        end
        verify(lock, read(staging, lock.commit), staging)
        reference = "refs/pray/recovery"
        Objects.git(staging, "update-ref", reference, lock.commit)
        initialize_cache(lock.commit)
        Objects.fetch(directory, staging, reference, local: true, refetch: true)
        verify(lock, read(directory, lock.commit), directory)
      end
    end
  end
end
