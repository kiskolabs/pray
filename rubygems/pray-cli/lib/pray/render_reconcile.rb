# frozen_string_literal: true

module Pray
  module RenderReconcile
    module_function

    def reconcile_content(existing, fresh, retired = {})
      RenderPatch.patch_rendered_content(existing, fresh, retired)
    end

    def checked_content(existing, fresh, retired, display, lock)
      return fresh if existing.empty? || existing == fresh

      unless lock&.target&.any? { |target| target.outputs.include?(display) }
        raise Error.render("Refusing to replace existing `#{display}`. Move it aside and include your notes as a local compose input before retrying.")
      end
      check_spans!(existing, fresh, display, lock)
      reconcile_content(existing, fresh, retired)
    end

    def current?(path, display, fresh, retired, lock)
      kind = RenderDest.destination_kind(path)
      return false if kind == :missing

      RenderDest.fail_if_symlink!(path, display)
      unless kind == :regular
        raise Error.render("refusing to read `#{display}`; destination is not a regular file")
      end
      existing = RenderDest.decode_utf8(RenderDest.read_regular_bytes(path, display), display)
      existing == checked_content(existing, fresh, retired, display, lock)
    end

    def retired_span_checksums(previous_lockfile, target)
      current_ids = target.managed_spans.to_h { |span| [span.id, span.ideal_checksum] }
      Array(previous_lockfile&.managed_span).filter_map do |span|
        next unless span.target == target.path
        next if current_ids[span.id]

        [span.id, span.ideal_checksum]
      end.to_h
    end

    def existing_markers!(existing, display, spans)
      markers = existing.include?("<!-- pray:") ? Verify.marker_positions(existing.lines(chomp: true)) : {}
      raise Error.render(Verify.marker_error(display).message) unless markers
      return markers unless spans.any? { |span| span.target == display }
      return markers if !markers.empty? && spans.any? { |span| span.target == display && markers.key?(span.id) }

      raise Error.render(
        "Refusing to replace `#{display}`: no locked marker pairs remain. " \
        "Save a copy outside the project and reconcile local edits before restoring the markers."
      )
    end

    def check_spans!(existing, fresh, display, lock)
      spans = lock.managed_span
      markers = existing_markers!(existing, display, spans)
      expected = Verify.marker_positions(fresh.lines(chomp: true))
      raise Error.render(Verify.marker_error(display).message) unless expected

      spans.each do |span|
        next unless span.target == display && markers.key?(span.id) && expected.key?(span.id)

        checksum = markers[span.id][2]
        ideal = expected.delete(span.id)[2]
        next if checksum == span.ideal_checksum || checksum == ideal

        raise Error.render(
          "conflict: managed span `#{span.id}` in `#{display}` differs from lock and from " \
          "fresh render (`#{span.package}::#{span.export}`).\n" \
          "Restore the managed block, or move the file aside to preserve your changes before regenerating it."
        )
      end
      expected.each do |id, (_, _, ideal)|
        next unless markers.key?(id) && markers[id][2] != ideal

        raise Error.render(
          "Refusing to overwrite untracked block `#{id}` in `#{display}`. Move the block aside to preserve your changes."
        )
      end
    end
  end
end
