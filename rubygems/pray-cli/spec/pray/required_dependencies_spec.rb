# frozen_string_literal: true

require "spec_helper"
require_relative "../../../../usr/scripts/selection-model"

RSpec.describe "required dependency resolution" do
  SelectionModel.cases.each do |model|
    it "resolves #{model.name} from the local catalog" do
      Dir.mktmpdir do |root|
        model.write(root)
        path = File.join(root, "Prayfile")
        expected = model.selection
        unless expected
          expect { Pray.resolve_project(path, offline: true) }.to raise_error(Pray::Error)
          next
        end

        project = Pray.resolve_project(path, offline: true)
        expect(project.packages.map { |package| [package.spec.name, package.spec.version] }.sort).to eq(expected)
        expect(project.manifest).to eq(Pray.parse_manifest(File.read(path)))
        rendered = Pray.render_project(project).first
        expect(rendered.managed_spans.map(&:package)).to eq(model.roots.map { |key| "sample/#{key}" })
        lines = rendered.content.lines(chomp: true)
        rendered.managed_spans.each do |span|
          expect(lines.values_at(span.open_line - 1, span.close_line - 1)).to eq(["<!-- pray:#{span.id} -->"] * 2)
        end
      end
    end
  end

  it "resolves an unqualified local sibling without binding it to a destination" do
    Dir.mktmpdir do |root|
      model = SelectionModel.new("name" => "local", "roots" => ["a"], "required" => [["a", "b", "*"]])
      model.write(root)
      %w[a b].each do |key|
        file = File.join(root, key, "#{key}.prayspec")
        File.write(file, File.read(file).sub("sample/b", "b"))
      end
      project = Pray.resolve_project(File.join(root, "Prayfile"), offline: true)
      expect(project.packages.map(&:spec).map(&:name)).to contain_exactly("sample/a", "b")
    end
  end
end
