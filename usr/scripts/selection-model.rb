# frozen_string_literal: true

require "json"
require "set"

# A finite catalog with a single ordinary release per package.
# The oracle uses reachability and set membership, independent of all three resolvers.
class SelectionModel
  def self.cases
    graphs = JSON.parse(File.read(File.expand_path("../../fixtures/resolver/selection/graphs.json", __dir__)))
    [10, 100].each do |load|
      roots = Array.new(load) { |index| "parent#{index}" }
      edges = roots.map { |key| [key, "d", key == roots.first ? "1.0.0" : "~> 1.0"] }
      graphs << {"name" => "shared-#{load}", "roots" => roots, "required" => edges}
    end
    [%w[a b], %w[b a], %w[a]].product(%w[required optional], ["~> 1.0", "~> 2.0"]).each do |roots, kind, range|
      graphs << {"name" => "#{roots.join}-#{kind}-#{range}", "roots" => roots,
                 "pins" => {"b" => "1.0.0"}, kind => [["a", "b", range]]}
    end
    ["^1.2", "~> 1.2", "^0.2", "^0.2.1", "^0.0.1", "~> 1.2.0"].each do |range|
      %w[0.0.1 0.0.2 0.2.1 0.3.0 1.2.0 1.3.0 2.0.0].each do |version|
        graphs << {"name" => "#{range}-#{version}", "roots" => ["b"],
                   "pins" => {"b" => range}, "version" => version}
      end
    end
    graphs.map { |graph| new(graph) }
  end

  attr_reader :name, :roots

  def initialize(graph)
    @name = graph.fetch("name")
    @roots = graph.fetch("roots")
    @required = graph.fetch("required", [])
    @optional = graph.fetch("optional", [])
    @legacy = graph.fetch("legacy", false)
    @pins = graph.fetch("pins", {})
    @versions = (%w[a b c d] | roots).to_h { |key| [key, "1.0.0"] }
    @versions["b"] = graph.fetch("version", "1.0.0")
  end

  def selection
    reach = @required.map { |from, to, _| [from, to] }.to_set
    @versions.each_key do |via|
      incoming = reach.select { |_, to| to == via }
      outgoing = reach.select { |from, _| from == via }
      incoming.product(outgoing).each { |left, right| reach.add([left.first, right.last]) }
    end
    selected = roots | reach.filter_map { |from, to| to if roots.include?(from) }
    return if selected.any? { |key| !@versions.key?(key) || reach.include?([key, key]) }
    return unless roots.all? { |key| accepts?(key, @pins.fetch(key, "*")) }

    (@required + @optional).each do |from, to, range|
      next unless selected.include?(from) && selected.include?(to)
      return unless accepts?(to, range)
    end
    selected.sort.map { |key| ["sample/#{key}", @versions.fetch(key)] }
  end

  def write(root)
    @versions.each do |key, version|
      directory = File.join(root, key)
      Dir.mkdir(directory)
      File.write(File.join(directory, "note.md"), "Text #{key}\n")
      lines = [%(Package::Specification.new do |spec|), %(  spec.name = "sample/#{key}"),
               %(  spec.version = "#{version}"), '  spec.files = ["note.md"]',
               '  spec.exports = {"note" => {type: "fragment", path: "note.md"}}']
      {"add_dependency" => @required, "add_optional_dependency" => @optional}.each do |method, edges|
        edges.each do |from, to, range|
          lines << %(  spec.#{method} "sample/#{to}", "#{range}") if key == from
        end
      end
      File.write(File.join(directory, "#{key}.prayspec"), (lines + ["end"]).join("\n") + "\n")
    end
    lines = roots.map { |key| %(  pray "sample/#{key}", "#{@pins.fetch(key, "*")}", path: "#{key}") }
    body = @legacy ? ['target :notes do', '  output "A.md"', "end", *lines] : ['compose "A.md" do', *lines, "end"]
    File.write(File.join(root, "Prayfile"), (['prayfile "1"'] + body).join("\n") + "\n")
  end

  private

  def accepts?(key, range)
    version = @versions.fetch(key)
    case range
    when "*" then true
    when "1.0.0" then version == range
    when "~> 1.0" then version.start_with?("1.")
    when "~> 2.0" then version.start_with?("2.")
    when "~> 1.2", "^1.2" then version.start_with?("1.") && version.split(".")[1].to_i >= 2
    when "~> 1.2.0" then version.start_with?("1.2.")
    when "^0.2" then version.start_with?("0.2.")
    when "^0.2.1" then version.start_with?("0.2.") && version.split(".").last.to_i >= 1
    when "^0.0.1" then version == "0.0.1"
    else raise "unmodeled constraint #{range}"
    end
  end
end
