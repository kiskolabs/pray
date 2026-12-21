# frozen_string_literal: true

require_relative "settings"
require_relative "report"

module Pray
  module Analysis
    MAX_BYTES = 8 * 1024 * 1024

    class Budget
      attr_reader :remaining

      def initialize
        @remaining = MAX_BYTES
        @files = @tokens = 0
      end

      def accept(size)
        @remaining -= size
        @files += 1
        Analysis.limit! if @remaining.negative? || @files > 512
      end

      def token
        @tokens += 1
        Analysis.limit! if @tokens > 250_000
      end
    end

    module_function

    def limit!
      raise Error.render("analysis limit exceeded; select fewer exports or cases")
    end

    def normalize(name)
      Pathname.new(PathSafety.validate_destination_path!(name)).cleanpath.to_s
    end

    def read(root, name, remaining)
      relative = normalize(name)
      RenderDest.ensure_safe_destination_ancestors!(root, relative, relative)
      path = File.join(root, relative)
      stat = File.lstat(path)
      raise Error.integrity("expected a regular file: #{relative}") unless stat.file?
      limit! if stat.size > remaining
      bytes = RenderDest.read_regular_bytes(path, relative)
      limit! if bytes.bytesize > remaining
      bytes.force_encoding(Encoding::UTF_8)
    end

    def control(root, path)
      relative = Pathname.new(path).relative_path_from(Pathname.new(root)).to_s
      text = read(root, relative, MAX_BYTES)
      raise Error.integrity("invalid UTF-8 in #{relative}") unless text.valid_encoding?
      text
    end

    def workspace(root, options, budget)
      raise Error.verify("run pray install before analyzing a workspace") unless File.exist?(Invocation.lockfile_path)

      lock = LockfileIO.parse_lockfile(control(root, Invocation.lockfile_path), complete: true)
      manifest = Pray.parse_manifest(control(root, Invocation.manifest_path))
      paths = destinations(manifest, lock)
      report = Report.new("applied", options, budget)
      paths.sort.each { |name, compose| report.add(name, read(root, name, budget.remaining), compose: compose) }
      {"scope" => "workspace", "environment" => lock.environment, "reports" => [report.output]}
    end

    def destinations(manifest, lock)
      outputs = manifest.targets.flat_map(&:outputs).map { |path| normalize(path) }.to_set
      trees = manifest.targets.flat_map { |target| target.skills.map { |path| [target, "#{normalize(path)}/"] } }
      packages = manifest.packages.to_h { |package| [package.name, package] }
      stale = "locked destination outside Prayfile selection; run pray install"
      paths = {}
      lock.target.flat_map(&:outputs).each do |name|
        path = normalize(name)
        raise Error.verify(stale) unless outputs.include?(path)

        paths[path] = true
      end
      lock.provisioned.each do |file|
        path = normalize(file.path)
        package = packages.fetch(file.package) { raise Error.verify(stale) }
        raise Error.verify(stale) unless selected?(package, path, trees)

        paths[path] ||= false
      end
      paths
    end

    def selected?(package, path, trees)
      return true if package.file && normalize(package.file) == path
      trees.any? do |target, prefix|
        path.start_with?(prefix) && Destination.package_bound_to_tree?(package, target)
      end
    end
  end
end
