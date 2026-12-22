# frozen_string_literal: true

module Pray
  module CLI
    def latest_project(package, options, manifest_text, reports)
      project = resolve_current_project(options)
      if package && project.manifest.packages.none? { |entry| entry.name == package }
        raise Error.manifest("package #{package} not found")
      end

      manifest_updates = []
      project.packages.each do |resolved|
        next if package && resolved.declaration.name != package
        next unless resolved.registry_latest_version
        next if Constraint.version_satisfies(resolved.registry_latest_version, resolved.declaration.constraint)

        new_constraint = Constraint.latest_constraint_for_package(
          resolved.declaration.constraint,
          resolved.registry_latest_version
        )
        unless Constraint.version_satisfies(resolved.registry_latest_version, new_constraint)
          raise Error.resolution(
            "derived constraint #{new_constraint} does not admit registry latest #{resolved.registry_latest_version} for #{resolved.declaration.name}"
          )
        end

        manifest_updates << {
          name: resolved.declaration.name,
          from_constraint: resolved.declaration.constraint,
          to_constraint: new_constraint,
          registry_latest_version: resolved.registry_latest_version
        }
        updated = resolved.declaration.dup
        updated.constraint = new_constraint
        manifest_text = Pray.replace_package_declaration(manifest_text, updated)
      end

      previous = File.exist?(lockfile_path) ? Pray.read_lockfile(lockfile_path) : nil
      upstream_plans = Upstream.plan_path_upstream_latest_constraints(
        project, previous, package, options
      )
      reports << -> { print_latest_constraint_plans(manifest_updates, upstream_plans) } if reports
      options.update_manifest = manifest_text
      return project if manifest_updates.empty? && project.packages.none? { |entry| entry.upstream || entry.git_upstream }

      options.upstream_constraints = upstream_plans.to_h { |plan| [plan.package_name, plan.new_constraint] }
      resolve_current_project(options)
    end

    def print_latest_constraint_plans(manifest_updates, upstream_plans)
      if manifest_updates.empty? && upstream_plans.empty?
        Terminal.println_stdout("All package constraints already allow latest versions")
        return
      end

      manifest_updates.each do |update|
        Terminal.println_stdout(
          "Prayfile: #{update[:name]} constraint #{update[:from_constraint]} -> #{update[:to_constraint]} " \
          "(registry latest #{update[:registry_latest_version]})"
        )
      end
      upstream_plans.each do |plan|
        Terminal.println_stdout(
          "#{plan.package_name} upstream #{plan.current_constraint} -> #{plan.new_constraint} (latest #{plan.latest_version})"
        )
      end
    end
  end
end
