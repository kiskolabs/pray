# frozen_string_literal: true

module Pray
  module ResolveDeps
    class Observed
      def initialize
        @pairs = {}
      end

      def remember(parent, replacement)
        name = parent.declaration.name
        return unless @pairs && !@pairs.key?(name)

        releases = {parent.spec.version => release_pins(parent), replacement.spec.version => release_pins(replacement)}
        @pairs[name] = [parent.declaration, releases]
      end

      def combine(roots, selected)
        return false unless @pairs && !@pairs.empty?

        observed = @pairs
        @pairs = nil
        variables = {}
        options = []
        roots.each_key do |name|
          parent = selected[name]
          next unless parent

          declaration, releases = observed[name]
          if declaration == parent.declaration && releases.key?(parent.spec.version)
            variables[options.size] = [parent, releases.keys]
            options.concat(releases.values)
          else
            pins = release_pins(parent)
            options.push(pins, pins)
          end
        end
        choices = compatible_choices(options)
        return false unless choices

        changed = false
        variables.each do |index, (parent, versions)|
          chosen = versions[choices[index] ? 0 : 1]
          next if chosen == parent.spec.version

          declaration = parent.declaration
          replacement = yield(ResolveDeps.with_constraints(declaration, [declaration.constraint, "=#{chosen}"]))
          replacement.declaration = declaration
          selected[declaration.name] = replacement
          changed = true
        end
        changed
      end

      private

      def release_pins(package)
        package.spec.dependencies.filter_map do |edge|
          next if edge.optional

          version = ResolveDeps.exact_pin(edge)
          [edge.name, version] if version
        end
      end

      # Each parent has two consecutive entries. An incompatible pin rules
      # out one entry and therefore requires its neighbor.
      def compatible_choices(options)
        claims = Hash.new { |hash, name| hash[name] = [] }
        options.each_with_index do |pins, index|
          pins.each { |name, version| claims[name] << [index, version] }
        end
        chosen = {}
        0.step(options.size - 1, 2) do |index|
          next if chosen[index] || chosen[index + 1]

          forced = force_choice(index, options, claims, chosen) || force_choice(index + 1, options, claims, chosen)
          return nil unless forced

          chosen.merge!(forced)
        end
        chosen
      end

      def force_choice(index, options, claims, chosen)
        forced = {}
        expanded = {}
        pending = [index]
        until pending.empty?
          choice = pending.pop
          next if forced[choice] || chosen[choice]
          return if forced[choice ^ 1] || chosen[choice ^ 1]

          forced[choice] = true
          options.fetch(choice).each do |name, version|
            next if expanded[name] == version
            return nil if expanded.key?(name)

            expanded[name] = version
            claims.fetch(name).each { |other, pin| pending << (other ^ 1) unless pin == version }
          end
        end
        forced
      end
    end
  end
end
