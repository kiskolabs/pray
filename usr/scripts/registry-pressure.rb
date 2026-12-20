# frozen_string_literal: true

def publish_batch(root, names, catalog, version)
  lines = names.map do |name|
    RegistryModel.write_package(root, name, version, catalog)
    %(pray "sample/#{name}", path: "#{name}")
  end
  File.write(File.join(root, "Prayfile"), (['prayfile "1"'] + lines).join("\n") + "\n")
  run(:rust, root, "publish", "--root", File.join(root, "distribution"))
end

def shared_registry(root, names)
  releases = {
    "1.0.0" => {"common" => "1.0.0"},
    "1.1.0" => {"common" => "2.0.0"},
    "1.5.0" => {"common" => "2.0.0"}
  }
  catalog = names.to_h { |name| [name, releases] }.merge("common" => {"1.0.0" => {}, "2.0.0" => {}})
  catalog.each_key { |name| Dir.mkdir(File.join(root, name)) }
  %w[1.0.0 2.0.0].each { |version| publish_batch(root, ["common"], catalog, version) }
  releases.each do |version, edges|
    RegistryModel.write_package(root, "common", edges.fetch("common"), catalog)
    publish_batch(root, names, catalog, version)
  end
end

def registry_pressure
  names = Array.new(100) { |index| "p#{index}" }
  Dir.mktmpdir do |source|
    shared_registry(source, names)
    [1, 10, 100].each do |load|
      roots = names.take(load).to_h { |name| [name, "*"] }.merge("common" => "1.0.0")
      # Only the oldest release of every parent accepts the explicit common pin.
      expected = roots.transform_values { "1.0.0" }
      3.times do |iteration|
        TOOLS.keys.rotate(iteration).each do |tool|
          Dir.mktmpdir do |root|
            FileUtils.cp_r(File.join(source, "distribution"), root)
            times = check_install(tool, root, roots, expected)
            puts JSON.generate(tool: tool, load: load, iteration: iteration, **times)
          end
        end
      end
    end
  end
end
