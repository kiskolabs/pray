# frozen_string_literal: true

module Pray
  module Verify
    module_function

    def checked_destination(root, target)
      PathSafety.validate_destination_path!(target)
      RenderDest.ensure_safe_destination_ancestors!(root, target, target)
      File.join(root, target)
    end

    def inspect_locked_destinations(project_root, lockfile)
      report = VerificationReport.new
      lockfile.managed_span.group_by(&:target).each do |target_path, spans|
        absolute_path = checked_destination(project_root, target_path)
        unless File.exist?(absolute_path)
          report.findings << VerificationFinding.new(
            kind: "verify_error",
            message: "Rendered file `#{target_path}` is missing. Run `pray install` to generate it."
          )
          next
        end

        text = RenderDest.decode_utf8(
          RenderDest.read_regular_bytes(absolute_path, target_path),
          target_path
        )
        lines = text.lines(chomp: true)
        markers = marker_positions(lines)
        unless markers
          report.findings << marker_error(target_path)
          next
        end
        yield markers, lines.size if block_given?
        spans.each do |span|
          marker = markers[span.id]
          unless marker
            report.findings << VerificationFinding.new(
              kind: "removed_prayer",
              message: "`#{target_path}` is missing managed marker `#{span.id}` for `#{span.package}::#{span.export}`. Save a copy outside the project and reconcile local edits before restoring the markers."
            )
            next
          end
          next if marker[2] == span.ideal_checksum

          report.findings << VerificationFinding.new(
            kind: "custom_implementation",
            message: "`#{target_path}` marker `#{span.id}` (`#{span.package}::#{span.export}`) differs from the locked content. Restore the managed block, or move the file aside to preserve your changes before regenerating it."
          )
        end
        find_orphan_marker_findings(spans, markers, target_path).each do |finding|
          report.findings << finding
        end
      end
      report
    end
  end
end
