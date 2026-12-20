# frozen_string_literal: true

module Pray
  module ResolveDeps
    module_function

    def repair_parents(roots, pins, selected, unavailable, tried, history, observed, &resolve_one)
      parents = required_parents(selected)
      return false if unavailable.any? { |name| !parents.key?(name) }

      return false if conflicting_pins?(pins, selected)

      targets = unavailable.sort
      targets.each do |target|
        names = parents.delete(target)
        next unless names

        pin = pins[target]
        changed = false
        names = names.uniq.sort
        branch = names.find { |name| changed_parent?(selected.fetch(name), history) }
        names.each do |name|
          parent = selected.fetch(name)
          next if pin && accepts_dependency?(parent, target, pin)

          targets << name
          replacement = alternative_parent(parent, target, pins, tried, history, branch, &resolve_one)
          next unless replacement

          unless pin
            history << [parent.declaration, parent.spec.version, replacement.spec.version]
            observed.remember(parent, replacement) if roots.key?(name)
          end
          replacement.declaration = parent.declaration
          selected[name] = replacement
          # Only explicit parents of an exact root must all accept its pin.
          return true unless pin && roots.key?(name)

          changed = true
        end
        return true if changed
      end
      restore_parent(selected, targets, history, &resolve_one) || observed.combine(roots, selected, &resolve_one)
    end

    def conflicting_pins?(pins, selected)
      fixed = {}
      pins.each_key do |name|
        parent = selected[name]
        next unless parent

        parent.spec.dependencies.each do |edge|
          next if edge.optional

          pin = exact_pin(edge)
          next unless pin
          return true if fixed.key?(edge.name) && !Constraint.version_satisfies(fixed[edge.name], edge.constraint)

          fixed[edge.name] = pin
        end
      end
      false
    end

    def required_parents(selected)
      parents = Hash.new { |hash, name| hash[name] = [] }
      selected.each do |name, package|
        package.spec.dependencies.each { |edge| parents[edge.name] << name unless edge.optional }
      end
      parents
    end

    def restore_parent(selected, targets, history)
      while (index = history.rindex { |entry, _, _| targets.include?(entry.name) })
        declaration, version, chosen = history.delete_at(index)
        parent = selected[declaration.name]
        next unless parent && parent.declaration == declaration && parent.spec.version == chosen

        restored = yield(with_constraints(declaration, [declaration.constraint, "=#{version}"]))
        restored.declaration = declaration
        selected[declaration.name] = restored
        return true
      end
      false
    end

    def exact_pin(entry)
      entry.constraint.strip[/\A=?\s*(\d+\.\d+\.\d+)\z/, 1]
    end

    def alternative_parent(parent, target, pins, tried, history, branch)
      declaration = parent.declaration
      version = parent.spec.version
      return unless parent.registry_latest_version
      return if declaration.constraint.split(",").any? { |rule| rule.strip.delete_prefix("=").strip == version }

      return unless new_attempt?(tried, parent, target, branch, history)

      [true, false].each do |higher|
        next if higher && already_scanned?(parent, history)

        bounds = [declaration.constraint]
        bounds << ">#{version}" if higher
        upper = higher ? nil : version
        loop do
          choice = with_constraints(declaration, upper ? bounds + ["<#{upper}"] : bounds)
          candidate = yield(choice)
          upper = candidate.spec.version
          next if history.any? { |entry, old, _| entry.name == declaration.name && old == upper }
          next unless satisfies_pins?(candidate, pins)

          return candidate if pins.key?(target) || relaxes_dependency?(parent, candidate, target)
        end
      rescue Registry::NoVersion
        next
      end
      nil
    end

    def new_attempt?(tried, parent, target, branch, history)
      attempts = tried[[target, parent.declaration.name, parent.spec.version]] ||= []
      peer = branch unless changed_parent?(parent, history)
      return false if attempts.include?(peer) || (peer && attempts.compact.size >= 2)

      attempts << peer
    end

    def already_scanned?(parent, history)
      parent.registry_latest_version == parent.spec.version || changed_parent?(parent, history)
    end

    def changed_parent?(parent, history)
      history.any? do |entry, _, chosen|
        entry == parent.declaration && chosen == parent.spec.version
      end
    end

    def satisfies_pins?(package, pins)
      package.spec.dependencies.all? do |edge|
        pin = pins[edge.name]
        edge.optional || !pin || Constraint.version_satisfies(pin, edge.constraint)
      end
    end

    def accepts_dependency?(package, target, pin)
      required_constraints(package, target).all? { |rule| Constraint.version_satisfies(pin, rule) }
    end

    def relaxes_dependency?(parent, replacement, target)
      old = required_constraints(parent, target)
      updated = required_constraints(replacement, target)
      return false if old == updated

      updated.none? do |clause|
        version = clause.delete_prefix("=").strip
        version.match?(/\A\d+\.\d+\.\d+\z/) && old.all? { |rule| Constraint.version_satisfies(version, rule) }
      end
    end

    def required_constraints(package, target)
      package.spec.dependencies.filter_map { |edge| edge.constraint if !edge.optional && edge.name == target }
    end
  end
end
