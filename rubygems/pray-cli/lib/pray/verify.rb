# frozen_string_literal: true

module Pray
  VerificationFinding = Struct.new(:kind, :message) do
    def warning? = kind == "orphan_marker"
    def error? = !warning?
  end

  VerificationReport = Struct.new(:findings) do
    def initialize(findings: [])
      super
    end

    def clean? = findings.empty?
    def warnings? = findings.any?(&:warning?)
    def errors? = findings.any?(&:error?)
  end

  module Verify
    module_function

    def inspect_project(project, lockfile)
      collect_verification_report(project, lockfile)[0]
    end

    def verify_project(project, lockfile, strict: false)
      report, _, fresh = collect_verification_report(project, lockfile)
      if strict && report.clean?
        expected = fresh.values.flat_map(&:managed_spans)
        keys = ->(spans) { spans.map { |s| [s.target, s.id] } }
        shared = (keys.call(expected) & keys.call(lockfile.managed_span)).to_set
        evidence = lambda do |s|
          id = s.id if shared.include?([s.target, s.id])
          [s.target, id, s.package, s.export, s.source_checksum, s.ideal_checksum]
        end
        unless expected.map(&evidence).tally == lockfile.managed_span.map(&evidence).tally
          raise Error.verify("managed span evidence differs from render")
        end
      end
      return report if report.clean?

      if strict || report.errors?
        raise Error.verify(format_verification_report(report))
      end

      report
    end

    def drift_project(project, lockfile)
      report, rendered_targets, fresh_targets = collect_verification_report(project, lockfile)
      fresh_targets.each do |path, fresh_target|
        on_disk = rendered_targets[path]
        retired = RenderReconcile.retired_span_checksums(lockfile, fresh_target)
        expected = if on_disk
          RenderReconcile.reconcile_content(on_disk, fresh_target.content, retired)
        else
          fresh_target.content
        end
        normalized_on_disk = Hashing.normalize_line_endings(on_disk) if on_disk
        unless normalized_on_disk == Hashing.normalize_line_endings(expected)
          report.findings << VerificationFinding.new(
            kind: "renderer_drift",
            message: "#{path} differs from fresh render"
          )
        end
        unless lockfile_targets(lockfile).include?(path)
          report.findings << VerificationFinding.new(
            kind: "renderer_drift",
            message: "#{path} is not tracked in lockfile"
          )
        end
      end

      if report.clean?
        report
      else
        raise Error.verify(format_drift_report(report))
      end
    end

    def collect_verification_report(project, lockfile)
      report = VerificationReport.new
      rendered_targets = {}
      fresh_targets = Render.render_project(project).to_h { |target| [target.path, target] }

      if project.manifest_hash != lockfile.manifest_hash
        report.findings << VerificationFinding.new(
          kind: "verify_error",
          message: "The manifest hash differs from `Prayfile.lock`. Check whether Prayfile changed or another CLI computed the hash. Run `pray plan` before `pray install`."
        )
      end

      locked_packages = lockfile.package.to_h { |entry| [entry.name, entry] }
      if locked_packages.size != lockfile.package.size
        report.findings << VerificationFinding.new("package_integrity", "duplicate package name in lockfile")
      end
      project.packages.each do |package|
        locked = locked_packages.delete(package.declaration.name)
        if locked
          if locked.tree_hash != package.tree_hash || locked.artifact_hash != package.artifact_hash
            report.findings << VerificationFinding.new(
              kind: "package_integrity",
              message: "Package `#{package.declaration.name}` no longer matches the locked tree hash or artifact hash. Run `pray install` to re-resolve packages."
            )
          end
          if locked.version != package.spec.recorded_version
            report.findings << VerificationFinding.new(
              kind: "verify_error",
              message: "Package `#{package.declaration.name}` resolved to version #{package.spec.recorded_version} but `Prayfile.lock` has #{locked.version}. Run `pray install` to refresh the lockfile."
            )
          end
        else
          report.findings << VerificationFinding.new(
            kind: "verify_error",
            message: "Package `#{package.declaration.name}` is declared in Prayfile but missing from `Prayfile.lock`. Run `pray install` to update the lockfile."
          )
        end
      end
      locked_packages.each_value do |locked|
        report.findings << VerificationFinding.new(
          kind: "verify_error",
          message: "Package `#{locked.name}` is in `Prayfile.lock` but not declared in Prayfile. Remove it from the lockfile with `pray install` or add it back to Prayfile."
        )
      end

      target_spans = lockfile.managed_span.group_by(&:target)
      fresh_targets.each_key { |target_path| target_spans[target_path] ||= [] }
      target_spans.each do |target_path, spans|
        absolute_path = checked_destination(project.project_root, target_path)
        unless File.exist?(absolute_path)
          report.findings << VerificationFinding.new(
            kind: "verify_error",
            message: "Rendered file `#{target_path}` is missing. Run `pray install` to generate it."
          )
          next
        end

        text = RenderDest.decode_utf8(RenderDest.read_regular_bytes(absolute_path, target_path), target_path)
        rendered_targets[target_path] = text
        lines = text.lines(chomp: true)
        markers = marker_positions(lines)
        unless markers
          report.findings << marker_error(target_path)
          next
        end
        spans.each do |span|
          marker = markers[span.id]
          if marker.nil?
            report.findings << VerificationFinding.new(
              kind: "removed_prayer",
              message: "`#{target_path}` is missing managed marker `#{span.id}` for `#{span.package}::#{span.export}`. Save a copy outside the project and reconcile local edits before restoring the markers."
            )
          else
            _open_line, _close_line, checksum = marker
            if checksum != span.ideal_checksum
              report.findings << VerificationFinding.new(
                kind: "custom_implementation",
                message: "`#{target_path}` marker `#{span.id}` (`#{span.package}::#{span.export}`) differs from the locked content. Restore the managed block, or move the file aside to preserve your changes before regenerating it."
              )
            end
          end
        end
        fresh_lines = fresh_targets[target_path]&.content&.lines(chomp: true)
        summary = VerifyPosition.summarize_position_drift(
          target_path,
          spans,
          markers,
          lines,
          fresh_lines,
          project.local_files
        )
        if summary
          report.findings << VerificationFinding.new(
            kind: "position_drift",
            message: VerifyPosition.format_position_drift_message(summary)
          )
        end
        find_orphan_marker_findings(spans, markers, target_path).each do |finding|
          report.findings << finding
        end
      end

      project.local_files.each do |local|
        next if local.optional
        next if File.exist?(local.path)

        report.findings << VerificationFinding.new(
          kind: "verify_error",
          message: Resolve.missing_local_embed_guidance(local.manifest_path)
        )
      end

      VerifyProvisioned.push_findings(project, report, lockfile)

      [report, rendered_targets, fresh_targets]
    end

    def find_orphan_marker_findings(spans, markers, target_path)
      tracked_ids = spans.to_h { |span| [span.id, true] }
      markers.keys.filter_map do |marker_id|
        next if marker_id == "0" || tracked_ids[marker_id]

        VerificationFinding.new(
          kind: "orphan_marker",
          message: "`#{target_path}` contains marker `#{marker_id}` that is not tracked in `Prayfile.lock`. Inspect and remove the block explicitly."
        )
      end
    end

    def marker_error(target)
      VerificationFinding.new(
        kind: "verify_error",
        message: "Repair duplicate, nested or unmatched managed markers in `#{target}` before retrying."
      )
    end

    def marker_positions(lines)
      markers = {}
      active = nil
      lines.each_with_index do |line, index|
        next if line.strip == "<!-- pray:0 ignore-comments -->"

        identifier = line[/\A\s*<!-- pray:([a-z0-9]+) -->\s*\z/, 1]
        unless identifier
          active[2] << line if active
          next
        end
        if active
          return nil unless active[0] == identifier

          markers[identifier] = [active[1], index + 1, Hashing.checksum_managed_body_line_refs(active[2])]
          active = nil
        else
          return nil if markers.key?(identifier)

          active = [identifier, index + 1, []]
        end
      end
      markers unless active
    end

    def lockfile_targets(lockfile)
      lockfile.target.flat_map(&:outputs)
    end

    def format_verification_report(report)
      report.findings.map { |finding| "#{finding.kind}: #{finding.message}" }.join("\n")
    end

    def format_drift_report(report)
      sections = {}
      report.findings.each do |finding|
        section = drift_section_for_kind(finding.kind)
        sections[section] ||= []
        sections[section] << finding
      end

      ordered = [
        "Lockfile changes",
        "Package changes",
        "Managed span changes",
        "Rendered file changes",
        "Warnings"
      ]
      lines = []
      ordered.each do |section|
        findings = sections[section]
        next unless findings

        lines << section
        findings.each do |finding|
          lines << "  #{finding.kind}: #{finding.message}"
        end
      end
      lines.join("\n")
    end

    def drift_section_for_kind(kind)
      case kind
      when "verify_error" then "Lockfile changes"
      when "package_integrity" then "Package changes"
      when "custom_implementation", "removed_prayer", "position_drift", "orphan_marker" then "Managed span changes"
      when "renderer_drift" then "Rendered file changes"
      else "Warnings"
      end
    end
  end
end
