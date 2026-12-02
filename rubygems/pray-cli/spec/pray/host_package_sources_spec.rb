# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require "tmpdir"

RSpec.describe "host package sources" do
  def write_host_prayer(install_root, source_handle, prayer_name)
    prayer_dir = File.join(install_root, "prayers", prayer_name)
    FileUtils.mkdir_p(File.join(prayer_dir, "exports"))
    File.write(
      File.join(prayer_dir, "#{prayer_name}.prayspec"),
      <<~SPEC
        Package::Specification.new do |spec|
          spec.name = "#{source_handle}/#{prayer_name}"
          spec.files = ["README.md", "exports/#{prayer_name}.md"]
          spec.exports = {
            "#{prayer_name}" => {
              type: "fragment",
              path: "exports/#{prayer_name}.md"
            }
          }
        end
      SPEC
    )
    File.write(File.join(prayer_dir, "README.md"), "readme\n")
    File.write(File.join(prayer_dir, "exports", "#{prayer_name}.md"), "# #{prayer_name}\n")
  end

  it "resolves host package sources via locator overrides" do
    Dir.mktmpdir do |root|
      project = File.join(root, "project")
      FileUtils.mkdir_p(project)
      host_packages = {}
      [
        ["gem", "kisko-guidance", "kisko", "working-rules"],
        ["npm", "@acme/agent-rules", "acme", "security-basics"]
      ].each do |kind, package_name, handle, prayer|
        install_root = File.join(root, "host-#{kind}")
        write_host_prayer(install_root, handle, prayer)
        host_packages[[kind, package_name]] = Pray::SourceRootLocator::HostPackageLocation.new(
          install_root: install_root,
          version: "1.0.0-#{kind}"
        )
      end
      File.write(
        File.join(project, "Prayfile"),
        <<~PRAYFILE
          prayfile "1"
          source "kisko", gem: "kisko-guidance"
          source "acme", npm: "@acme/agent-rules"
          compose "AGENTS.md" do
            pray "kisko/working-rules"
            pray "acme/security-basics"
          end
        PRAYFILE
      )
      options = Pray::ResolveOptions.new(host_packages: host_packages)
      resolved = Pray::Resolve.resolve_project_with_options(File.join(project, "Prayfile"), options)
      expect(resolved.packages.length).to eq(2)
      expect(resolved.source_revisions["kisko"]).to eq("1.0.0-gem")
      expect(resolved.source_revisions["acme"]).to eq("1.0.0-npm")
    end
  end

  it "only locates the host packages used by the manifest" do
    Dir.mktmpdir do |project|
      manifest = File.join(project, "Prayfile")
      install_root = File.join(project, "node_modules", "guidance")
      FileUtils.mkdir_p(install_root)
      File.write(manifest, <<~PRAYFILE)
        prayfile "1"
        source "unused", npm: "missing-guidance"
        source "rules", npm: "guidance"
        pray "rules/notes"
      PRAYFILE
      expect { Pray::Resolve.resolve_project(manifest) }.to raise_error(Pray::Error, /npm package guidance/)
      write_host_prayer(install_root, "rules", "notes")
      resolved = Pray::Resolve.resolve_project(manifest)
      expect(resolved.packages.length).to eq(1)
      expect(resolved.source_revisions).not_to have_key("unused")
    end
  end
end
