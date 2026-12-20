# frozen_string_literal: true

require "base64"
require "pathname"

module Pray
  class TransactionJournal
    MAX_SAVED = 64 * 1024 * 1024
    MAX_FILE = 32 * 1024 * 1024
    attr_reader :root

    def initialize(root, directory)
      @root = root
      @directory = directory
      @path = File.join(directory, "journal")
      @saved = 0
      @entries = 0
      @last_write = {}
    end

    def replace(path, before, after)
      return if before == after

      display = Pathname.new(File.expand_path(path)).relative_path_from(Pathname.new(root)).to_s.tr("\\", "/")
      destination(display)
      validate_budget(before, after)
      if @last_write.key?(display) && @last_write[display] != (before && Hashing.sha256_prefixed(before))
        raise changed(display)
      end
      raise changed(display) if self.class.snapshot(path) != before

      mode = before.nil? ? 0o644 : File.lstat(path).mode & 0o777
      unless File.exist?(@path)
        TransactionOwner.private_file(@path, &:fsync)
        TransactionRecords.append(@path, {"type" => "start", "version" => 1})
        TransactionOwner.sync_directory(@directory)
      end
      after_hash = after && Hashing.sha256_prefixed(after)
      TransactionRecords.append(@path, {"type" => "write", "entry" => {"path" => display,
                                                                       "before" => before.nil? ? nil : Base64.strict_encode64(before),
                                                                       "after_hash" => after_hash, "mode" => mode}})
      @last_write[display] = after_hash
      @saved += (before&.bytesize || 0) + (after&.bytesize || 0)
      @entries += 1
      install(display, before, after, mode, pending: @entries - 1)
    end

    def validate_budget(before, after)
      if [before, after].compact.any? { |bytes| bytes.bytesize > MAX_FILE }
        raise Error.render("destination exceeds the 32 MiB limit")
      end
      if @saved + (before&.bytesize || 0) + (after&.bytesize || 0) > MAX_SAVED || @entries == 10_000
        raise Error.render("project write exceeds the 64 MiB or 10000-file recovery limit")
      end
    end

    def destination(display)
      PathSafety.validate_destination_path!(display)
      if display == ".pray/write-state" || display.start_with?(".pray/write-state/")
        raise Error.render("destination overlaps project recovery state")
      end
      RenderDest.ensure_safe_destination_ancestors!(root, display, display)
      File.join(root, display)
    end

    def displaced(display)
      File.join(@directory, "#{Hashing.sha256_hex(display)}.held")
    end

    def refuse_unapplied(display, pending)
      TransactionRecords.append(@path, {"type" => "undone", "index" => pending}) if pending
      raise changed(display)
    end

    def install(display, expected, bytes, mode, pending: nil)
      path = destination(display)
      FileUtils.mkdir_p(File.dirname(path))
      destination(display)
      temporary = File.join(@directory, "#{SecureRandom.hex(16)}.stage")
      unless bytes.nil?
        TransactionOwner.private_file(temporary) do |file|
          file.write(bytes)
          file.chmod(mode & 0o777)
          file.fsync
        end
      end
      refuse_unapplied(display, pending) if self.class.snapshot(path) != expected

      destination(display)
      if expected
        held = displaced(display)
        raise changed(display) if self.class.snapshot(held)

        begin
          File.rename(path, held)
        rescue Errno::ENOENT
          refuse_unapplied(display, pending)
        end
        unless self.class.snapshot(held) == expected
          File.link(held, destination(display))
          sync_parents(path)
          File.unlink(held)
          TransactionOwner.sync_directory(@directory)
          refuse_unapplied(display, pending)
        end

        File.unlink(held)
      end
      destination(display)
      if bytes
        begin
          File.link(temporary, path)
        rescue Errno::EEXIST
          refuse_unapplied(display, pending)
        end
        File.unlink(temporary)
      elsif self.class.snapshot(path)
        refuse_unapplied(display, pending)
      end
      sync_parents(path)
    end

    def sync_parents(path)
      parent = File.dirname(path)
      loop do
        begin
          TransactionOwner.sync_directory(parent)
        rescue Errno::ENOENT
          nil
        end
        break if parent == root

        parent = File.dirname(parent)
      end
    end

    def recover
      clean_stages
      return unless File.exist?(@path)

      entries, undone, committed = TransactionRecords.read(@path)
      unless committed
        preflight(entries, undone) if entries.length > 1
        (entries.length - 1).downto(0) do |index|
          next if undone.include?(index)

          restore(entries[index])
          TransactionRecords.append(@path, {"type" => "undone", "index" => index})
        end
      end
      File.unlink(@path)
      TransactionOwner.sync_directory(@directory)
      @saved = @entries = 0
      clean_stages
    rescue ArgumentError
      raise Error.render("invalid recovery bytes")
    end

    def preflight(entries, undone)
      last = {}
      entries.each_with_index do |entry, index|
        break if undone.key?(index)

        path = entry.fetch("path")
        if (prior = last[path])
          before = original_bytes(entry)
          raise changed(path) unless (before && Hashing.sha256_prefixed(before)) == prior["after_hash"]
        end
        last[path] = entry
      end
      last.each_value { |entry| restore(entry, check_only: true) } if @entries.zero?
    end

    def original_bytes(entry)
      before = entry["before"].nil? ? nil : Base64.strict_decode64(entry["before"])
      raise Error.render("recovery file exceeds 32 MiB") if before && before.bytesize > MAX_FILE

      before
    end

    def restore(entry, check_only: false)
      before = original_bytes(entry)
      path = destination(entry["path"])
      current = self.class.snapshot(path)
      unless check_only
        held = displaced(entry["path"])
        if (bytes = self.class.snapshot(held))
          if current.nil?
            File.link(held, destination(entry["path"]))
            current = bytes
          elsif current != bytes
            raise changed(entry["path"])
          end
          sync_parents(path)
          File.unlink(held)
          TransactionOwner.sync_directory(@directory)
        end
      end
      if current != before
        current_hash = current.nil? ? nil : Hashing.sha256_prefixed(current)
        raise changed(entry["path"]) if !current.nil? && current_hash != entry["after_hash"]

        install(entry["path"], current, before, entry["mode"]) unless check_only
      end
      return if check_only

      # A prior recovery may have stopped before its directory sync completed.
      sync_parents(destination(entry["path"]))
    end

    def commit
      if File.exist?(@path)
        TransactionRecords.append(@path, {"type" => "commit"})
        File.unlink(@path)
        TransactionOwner.sync_directory(@directory)
      end
      clean_stages
    end

    def clean_stages
      Dir.children(@directory).each do |name|
        File.unlink(File.join(@directory, name)) if name.match?(/\A[a-f0-9]{32}\.stage\z/)
      end
    end

    def self.snapshot(path)
      (RenderDest.destination_kind(path) == :missing) ? nil : RenderDest.read_regular_bytes(path, path)
    end

    def changed(display)
      Error.render("`#{display}` changed during the interrupted write. Inspect your changes before retrying. Keep any recovery files in .pray/write-state")
    end
  end
end
