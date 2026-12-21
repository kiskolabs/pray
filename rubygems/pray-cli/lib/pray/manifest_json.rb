# frozen_string_literal: true

require "json"

module Pray
  module ManifestJson
    module_function

    def encode_compact(manifest)
      JSON.generate(manifest_fields(manifest))
    end

    def manifest_fields(manifest)
      fields = {
        "prayfile_version" => manifest.prayfile_version,
        "sources" => manifest.sources.map { |source| source_fields(source) },
        "targets" => manifest.targets.map { |target| target_fields(target) },
        "packages" => manifest.packages.map { |package| package_fields(package) },
        "local" => manifest.local.map { |entry| local_fields(entry) }
      }
      unless (manifest.publish_remotes || []).empty?
        fields["publish_remotes"] = manifest.publish_remotes.map { |remote| publish_remote_fields(remote) }
      end
      fields["symbols"] = manifest.symbols.sort.to_h unless manifest.symbols.empty?
      fields["symbols_policy"] = manifest.symbols_policy if manifest.symbols_policy
      %w[prayer_binds export_binds local_binds].each do |field|
        fields[field] = sorted(manifest[field]) unless manifest[field].empty?
      end
      fields["render"] = render_fields(manifest.render)
      fields
    end

    def sorted(value)
      value.is_a?(Hash) ? value.sort.to_h.transform_values { |item| sorted(item) } : value
    end

    def publish_remote_fields(remote)
      fields = {"name" => remote.name, "packages" => remote.packages}
      fields["path"] = remote.path if remote.path
      fields["url"] = remote.url if remote.url
      fields
    end

    def source_fields(source)
      fields = {
        "name" => source.name,
        "kind" => source.kind,
        "url" => source.url
      }
      fields["subdir"] = source.subdir if source.subdir
      fields["rev"] = source.rev if source.rev
      fields["tag"] = source.tag if source.tag
      fields
    end

    def target_fields(target)
      fields = {
        "name" => target.name,
        "outputs" => target.outputs,
        "skills" => target.skills,
        "commands" => target.commands,
        "rules" => target.rules,
        "max_bytes" => target.max_bytes,
        "mode" => target.mode || "legacy",
        "scoped" => target.scoped || false,
        "entries" => (target.entries || []).map { |entry| entry_fields(entry) }
      }
      fields["header"] = target.header unless target.header.nil?
      fields
    end

    def entry_fields(entry)
      if entry.kind == "package"
        {"kind" => "package", "name" => entry.name}
      else
        {"kind" => "local", "path" => entry.path}
      end
    end

    def package_fields(package)
      fields = {
        "name" => package.name,
        "constraint" => package.constraint,
        "source" => package.source,
        "exports" => package.exports,
        "targets" => package.targets,
        "features" => package.features,
        "groups" => package.groups,
        "optional" => package.optional,
        "path" => package.path,
        "git" => package.git,
        "tag" => package.tag,
        "rev" => package.rev,
        "tarball" => package.tarball,
        "oci" => package.oci
      }
      fields["only"] = package.only unless package.only.empty?
      fields["except"] = package.except unless package.except.empty?
      fields["file"] = package.file if package.file
      fields["roles"] = package.roles unless package.roles.nil? || package.roles.empty?
      fields["bound"] = true if package.bound
      fields
    end

    def local_fields(entry)
      fields = {
        "path" => entry.path,
        "position" => entry.position,
        "optional" => entry.optional
      }
      fields["bound"] = true if entry.bound
      fields["file"] = entry.file if entry.file
      fields
    end

    def render_fields(render)
      {
        "mode" => render.mode,
        "conflict" => render.conflict,
        "churn" => render.churn,
        "header" => render.header
      }
    end
  end
end
