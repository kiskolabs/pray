# frozen_string_literal: true

require "fileutils"

module Pray
  module Plan
    MaterializationPreview = Struct.new(
      :package_lines, :lockfile, :targets, :provisioned, :warnings
    )

    module_function

    def build_materialization_preview(project, rendered, lockfile, _lockfile_path, previous_lockfile)
      destinations = RenderDest.validate_destinations!(project, previous_lockfile)
      MaterializationPreview.new(
        package_lines: ApplyReport.local_summary_lines(previous_lockfile, project) +
          package_summary_lines(previous_lockfile, lockfile, project),
        lockfile: lockfile_change_status(previous_lockfile, lockfile),
        targets: rendered.map { |target| target_change(project, target, previous_lockfile) },
        provisioned: destinations.map { |file, status| [file.path, status.to_s] },
        warnings: []
      )
    end

    def print_materialization_report(preview, mode)
      puts (mode == :plan) ? "Plan" : "Install"
      preview.package_lines.each { |line| puts line }
      puts "Lockfile: #{preview.lockfile}"
      preview.targets.each do |path, change|
        puts "Target #{path}: #{change}"
      end
      preview.provisioned.each do |path, change|
        puts "Provisioned #{path}: #{change}"
      end
      preview.warnings.each { |warning| puts "Warning: #{warning}" }
    end

    def package_summary_lines(previous_lockfile, lockfile, _project)
      if previous_lockfile.nil?
        lockfile.package.map do |entry|
          "Package #{entry.name} #{entry.version} (new)"
        end
      else
        lockfile.package.filter_map do |entry|
          previous = previous_lockfile.package.find { |package| package.name == entry.name }
          next "Package #{entry.name} #{entry.version} (new)" unless previous
          if previous.git_upstream != entry.git_upstream && entry.git_upstream
            next "#{entry.name} Git upstream #{previous.git_upstream&.commit || "none"} -> #{entry.git_upstream.commit}"
          end
          next if previous.version == entry.version && previous.tree_hash == entry.tree_hash

          "Package #{entry.name} #{previous.version} -> #{entry.version}"
        end
      end
    end

    def lockfile_change_status(existing, lockfile)
      return "create" unless existing

      Pray.lockfiles_equivalent?(lockfile, existing) ? "unchanged" : "update"
    end

    def target_change(project, target, previous_lockfile)
      path = File.join(project.project_root, target.path)
      retired = RenderReconcile.retired_span_checksums(previous_lockfile, target)
      change = if !File.exist?(path)
        "write"
      elsif RenderReconcile.current?(path, target.path, target.content, retired, previous_lockfile)
        "unchanged"
      else
        "update"
      end
      [target.path, change]
    end

    def provisioned_change(project, file, previous_lockfile)
      [file.path, RenderDest.destination_status(project, file, previous_lockfile).to_s]
    end
  end
end
