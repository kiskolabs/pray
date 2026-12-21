# frozen_string_literal: true

require_relative "resolve_parent"
require_relative "resolve_choices"

module Pray
  module ResolveDeps
    module_function

    def resolve_required(roots, sources, &resolve_one)
      declarations = roots.to_h { |entry| [entry.name, entry] }
      raise Error.resolution("duplicate package declaration") if declarations.size != roots.size

      pins = nil
      previous = nil
      observed = Observed.new
      tried = {}
      misses = {}
      history = []
      reordered = {}
      loop do
        selected, errors, unavailable = resolve_pass(declarations, sources, previous, misses, &resolve_one)
        if errors.empty?
          unless registry_conflict?(selected, reordered)
            return selected.values unless previous

            return roots.map { |root| selected.delete(root.name) } + selected.values
          end
        else
          pins ||= declarations.transform_values { |entry| exact_pin(entry) }.compact
          unless errors.size == unavailable.size &&
              repair_parents(declarations, pins, selected, unavailable, tried, history, observed, &resolve_one)
            raise Error.resolution(errors.join("\n"))
          end
          reordered.clear
        end
        previous = selected
      end
    end

    def parent_order(packages)
      incoming = Hash.new(0)
      children = packages.transform_values do |package|
        package.spec.dependencies.reject(&:optional).map(&:name).each { |name| incoming[name] += 1 }
      end
      order = packages.keys.select { |name| incoming[name].zero? }
      order.each do |name|
        children.fetch(name, []).each do |target|
          incoming[target] -= 1
          order << target if incoming[target].zero?
        end
      end
      order
    end

    def resolve_pass(roots, sources, previous, misses)
      pending = roots.dup
      unavailable = []
      queue = previous ? parent_order(previous) + pending.keys : pending.keys
      constraints = pending.transform_values { |entry| [entry.constraint] }
      selected = {}
      errors = []
      queue.each do |name|
        root = pending.delete(name)
        next unless root

        declaration = with_constraints(root, constraints.fetch(name))
        if misses[name]&.first == declaration
          errors << misses.fetch(name).last
          unavailable << name
          next
        end
        cached = previous&.delete(name)
        package = (cached&.declaration == declaration) ? cached : yield(declaration)
        selected[name] = package
        enqueue_edges(package, selected, sources, pending, constraints, queue)
      rescue Error, Errno::ENOENT, Errno::ENOTDIR => error
        raise if error.is_a?(Error) && %i[parse render].include?(error.category)
        errors << "#{name}: #{error.message}"
        if error.is_a?(Registry::NoVersion)
          misses[name] = [declaration, errors.last]
          unavailable << name
        end
      end
      [selected, errors, unavailable]
    end

    def enqueue_edges(package, selected, sources, pending, constraints, queue)
      package.spec.dependencies.each do |edge|
        next if edge.optional || selected.key?(edge.name)

        if constraints.key?(edge.name)
          constraints[edge.name] << edge.constraint
        else
          pending[edge.name] = dependency_declaration(package.declaration, edge, sources)
          constraints[edge.name] = [edge.constraint]
          queue << edge.name
        end
      end
    end

    def registry_conflict?(selected, reordered)
      selected.each_value do |package|
        package.spec.dependencies.each do |edge|
          next if edge.optional

          target = selected.fetch(edge.name)
          if target.registry_latest_version
            next if Constraint.version_satisfies(target.spec.version, edge.constraint)

            key = [package.declaration.name, package.spec.version, edge.name, target.spec.version]
            return reordered[key] = true unless reordered[key]
          end
          target.spec.satisfy_constraint!(edge.constraint)
        end
      end
      false
    end

    def with_constraints(declaration, constraints)
      return declaration if constraints.one?

      clauses = constraints.uniq - ["*"]
      return declaration if clauses.empty?

      declaration.dup.tap { |copy| copy.constraint = clauses.join(",") }
    end

    def dependency_declaration(parent, edge, sources)
      if edge.name.include?("/")
        PathSafety.reject_unsafe_package_name!(edge.name)
      else
        LocalPrayer.validate_name!(edge.name)
      end
      # An implicit dependency has no destination, including in legacy targets.
      dependency = ManifestPackage.new(name: edge.name, constraint: edge.constraint, bound: true)
      if parent.path
        directory = File.dirname(parent.path)
        leaf = edge.name.split("/").last
        dependency.path = (directory == ".") ? leaf : File.join(directory, leaf)
        PathSafety.validate_project_relative_path!(dependency.path)
      else
        dependency.source = ResolveSource.implied_source_name(parent, sources)
        raise Error.resolution("declare a source or path for #{edge.name}") unless dependency.source
      end
      dependency
    end

    def reject_dependency_cycles(packages)
      return if packages.all? { |package| package.spec.dependencies.all?(&:optional) }

      edges = {}
      packages.each do |package|
        edges[package.declaration.name] = package.spec.dependencies.reject(&:optional).map(&:name)
      end
      cycle = DependencyGraph.find_dependency_cycle(edges)
      return unless cycle

      raise Error.resolution("dependency cycle detected: #{cycle.join(" -> ")}")
    end

    def validate_optional_referrals(packages)
      return if packages.all? { |package| package.spec.dependencies.none?(&:optional) }

      packages_by_name = packages.to_h { |package| [package.declaration.name, package] }
      packages.each do |package|
        package.spec.dependencies.select(&:optional).each do |dependency|
          target = packages_by_name[dependency.name]
          next unless target

          target.spec.satisfy_constraint!(dependency.constraint)
        rescue Error
          raise Error.resolution(
            "optional referral #{package.declaration.name} -> #{dependency.name} requires " \
              "#{dependency.constraint}, but selected version is #{target.spec.recorded_version}"
          )
        end
      end
    end
  end
end
