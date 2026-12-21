# frozen_string_literal: true

require "fileutils"

# Diagnostic builds only. Match each interval once, and fail closed on source drift.
class ResolutionProbe
  def initialize(directory)
    @copy = directory
  end

  def prepare
    directory = @copy
    raise "expected an empty directory" unless Dir.empty?(directory)
    paths = %w[Cargo.toml Cargo.lock crates testdata/shared/inputs
      npmjs/pray-core/package.json npmjs/pray-cli/scripts/compat-bench.mjs
      rubygems/pray-cli/lib rubygems/pray-cli/benchmarks]
    paths.each do |path|
      target = File.join(directory, path)
      FileUtils.mkdir_p(File.dirname(target))
      FileUtils.cp_r(path, target)
    end
    File.symlink(File.expand_path("npmjs/node_modules"), File.join(directory, "npmjs/node_modules"))
    rust
    startup_controls
    ruby
    # Insert timers before identifier minification, then use the shipping packer.
    core = File.join(directory, "npmjs/pray-core")
    system("npmjs/node_modules/.bin/tsc", "-p", "npmjs/pray-core/tsconfig.build.json",
      "--outDir", File.join(core, "dist"), out: $stderr, exception: true)
    node
    system("node", File.expand_path("npmjs/pray-core/scripts/pack-modules.mjs"),
      chdir: core, out: $stderr, exception: true)
    # Isolate single-framework controls from the shipping linker's initialization policy.
    manifest = "crates/pray-bench/Cargo.toml"
    original = File.read(File.join(directory, manifest))
    edit(manifest, 'build = "../pray-cli/build.rs"', "build = false")
    build_examples(%w[plain corefoundation security])
    File.write(File.join(directory, manifest), original)
    build_examples(%w[compat_bench startup])
  end

  private

  def build_examples(examples)
    system({"CARGO_TARGET_DIR" => File.join(@copy, "target")}, "cargo", "build", "--locked", "--offline",
      "--release", "-p", "pray-bench", *examples.flat_map { |name| ["--example", name] },
      chdir: @copy, out: $stderr, exception: true)
  end

  def edit(file, before, replacement)
    path = File.join(@copy, file)
    text = File.read(path)
    raise "ambiguous or missing point in #{file}: #{before}" unless text.scan(before).length == 1

    File.write(path, text.sub(before) { replacement })
  end

  def rust
    bench = "crates/pray-bench/examples/compat_bench.rs"
    markers = {
      manifest: ["let manifest_text =", "resolve_manifest_in_context(manifest_path,"],
      manifest_hash: ["let manifest_hash =", "let sources = source_map"],
      root: ["let PackageRootResolution {", "let mut reader ="],
      discover: ["let mut reader =", "let spec_text = reader.read_spec"],
      read: ["let spec_text = reader.read_spec", "let mut spec ="],
      parse: ["let mut spec =", "if spec.name !="],
      files: ["let file_bytes =", "crate::input_render::scan("],
      scan: ["crate::input_render::scan(", "let tree_hash ="],
      hash: ["let tree_hash =", "let export_bodies ="],
      bodies: ["let export_bodies =", "let skill_files ="]
    }
    names = markers.keys.map(&:to_s)
    File.open(File.join(@copy, "crates/pray-core/src/lib.rs"), "a") do |io|
      io.puts <<~RS

        pub mod probe {
            use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
            const N: usize = #{names.length};
            static CALLS: [AtomicU64; N] = [const { AtomicU64::new(0) }; N];
            static NANOS: [AtomicU64; N] = [const { AtomicU64::new(0) }; N];
            pub fn add(i: usize, time: std::time::Instant) {
                let elapsed = time.elapsed().as_nanos() as u64;
                CALLS[i].fetch_add(1, Relaxed);
                NANOS[i].fetch_add(elapsed, Relaxed);
            }
            pub fn snapshot() -> [u64; N] {
                std::array::from_fn(|i| NANOS[i].load(Relaxed))
            }
            pub fn flush(output: bool) {
                for (i, label) in #{names.inspect}.iter().enumerate() {
                    let calls = CALLS[i].swap(0, Relaxed);
                    let ns = NANOS[i].swap(0, Relaxed);
                    if output { println!("interval {label} calls={calls} ns={ns}"); }
                }
            }
        }
      RS
    end
    markers.each_value.with_index do |(first, last), index|
      file = "crates/pray-core/src/resolve_#{index < 2 ? 'project' : 'one'}.rs"
      edit(file, first, "let timer = std::time::Instant::now(); #{first}")
      edit(file, last, "crate::probe::add(#{index}, timer); #{last}")
    end
    edit(bench, "let selection =", "let entry = peak_rss_bytes().unwrap(); let selection =")
    edit(bench, "let start = checkpoint();", <<~RS)
      let start = checkpoint();
      if let Some(argv) = start { println!("startup entry={entry} argv={argv}"); }
    RS
    edit(bench, "let benchmark_started =", "pray_core::probe::flush(false); let benchmark_started =")
    edit(bench, "let resolve = enabled", "let mut samples = Vec::with_capacity(iterations + warmup); let resolve = enabled")
    operation = 'black_box(resolve_project(black_box(&manifest_path)).expect("resolve"));'
    edit(bench, operation, <<~RS)
      let clock = Instant::now();
      #{operation}
      samples.push((clock.elapsed().as_nanos(), pray_core::probe::snapshot()));
    RS
    edit(bench, "    Ok(())", <<~RS)
      pray_core::probe::flush(true);
      let mut previous = [0; #{names.length}];
      for (index, (duration, snapshot)) in samples.into_iter().enumerate() {
          if index >= warmup {
              print!("call duration={duration}");
              for (i, label) in #{names.inspect}.iter().enumerate() {
                  print!(" {label}={}", snapshot[i] - previous[i]);
              }
              println!();
          }
          previous = snapshot;
      }
      Ok(())
    RS
    # Same Cargo profile, dependencies, resource function, arguments and environment parsing.
    preamble = File.read(File.join(@copy, bench)).split("let temp = tempfile", 2).first
    File.write(File.join(@copy, bench.sub("compat_bench", "startup")), <<~RS)
      #![allow(dead_code, unused_imports, unused_variables)]
      #{preamble}
      black_box((enabled("setup"), iterations, warmup, package_count));
      Ok(())
      }
    RS
  end

  def startup_controls
    directory = File.join(@copy, "crates/pray-bench/examples")
    source = File.read(File.join(directory, "startup.rs"))
    plain = source.sub(/use pray_bench::.*?use std::/m, <<~RS.strip)
      #[path = "../src/resource.rs"]
      mod resource;
      use resource::peak_rss_bytes;
      use std::
    RS
    File.write(File.join(directory, "plain.rs"), plain)
    %w[CoreFoundation Security].each do |framework|
      File.write(File.join(directory, "#{framework.downcase}.rs"), plain + <<~RS)
        #[link(name = "#{framework}", kind = "framework")]
        extern "C" {}
      RS
    end
  end

  def ruby
    bench = "rubygems/pray-cli/benchmarks/compat_bench.rb"
    edit(bench, "PROFILE = ARGV", <<~'RB'.strip)
      $intervals = Hash.new { |hash, name| hash[name] = [0, 0] }
      def interval(name)
        start = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
        value = yield
        elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) - start
        row = $intervals[name]
        row[0] += 1
        row[1] += elapsed
        value
      end
      at_exit { $intervals.each { |name, (n, t)| puts "interval #{name} calls=#{n} ns=#{t}" } }
      PROFILE = ARGV
    RB
    edit(bench, "benchmark_started =", "$intervals.clear\n  benchmark_started =")
    markers = {
      manifest_hash: "manifest.manifest_hash",
      root: /resolve_package_root_with_metadata\(\n[^\n]+\n +\)/,
      discover: /(?<=spec_path = )find_prayspec_file\(root\)/,
      read: /SourcePath\.read\(root, File.basename\(spec_path\)[^\n]+/,
      parse: "Pray.parse_package_spec(spec_text)",
      files: "load_package_file_bytes(root, spec)",
      scan: "InputRender.scan(spec, file_bytes)",
      hash: "PackageSpec.tree_hash_from_file_bytes(file_bytes)",
      bodies: "load_export_bodies(file_bytes, spec, selected_exports)"
    }
    directory = "rubygems/pray-cli/lib/pray"
    manifest = /manifest_text = options\.update_manifest [^\n]+\n +manifest = Pray\.parse_manifest\(manifest_text\)/
    edit("#{directory}/resolve.rb", manifest,
      "manifest = interval(:manifest) { Pray.parse_manifest(options.update_manifest || Pray.read_manifest_text(manifest_path)) }")
    markers.each do |name, pattern|
      file = "#{directory}/resolve#{name == :manifest_hash ? '' : '_package'}.rb"
      value = File.read(File.join(@copy, file))[pattern] or raise "missing #{name}"
      edit(file, pattern, "interval(:#{name}) { #{value} }")
    end
  end

  def node
    file = "npmjs/pray-core/dist/resolve/project.js"
    bench = "npmjs/pray-cli/scripts/compat-bench.mjs"
    edit(bench, "const root = mkdtempSync", <<~'JS'.strip)
      globalThis.timings = {};
      globalThis.record = (name, start) => {
        const elapsed = process.hrtime.bigint() - start;
        const row = timings[name] ??= [0, 0n];
        row[0]++;
        row[1] += elapsed;
      };
      process.on("exit", () => {
        for (const [name, [n, t]] of Object.entries(timings))
          console.log("interval " + name + " calls=" + n + " ns=" + t);
      });
      const root = mkdtempSync
    JS
    edit(bench, "const benchmarkStarted =", "globalThis.timings = {};\n  const benchmarkStarted =")
    edit(file, "manifest = parseManifest(readManifestText(manifestPath))", "manifest = timedManifest(manifestPath)")
    File.open(File.join(@copy, file), "a") do |io|
      io.puts <<~JS
        function timedManifest(path) {
          const start = process.hrtime.bigint();
          const result = parseManifest(readManifestText(path));
          record("manifest", start);
          return result;
        }
      JS
    end
    {
      manifest_hash: "const manifestHashValue =", root: "const previous = lockfile?",
      discover: "const specPath =", read: "const specBytes =", parse: "const spec = parsePackageSpec",
      files: "const files = upstream?", scan: "scan(spec, files);", hash: "const treeHash =",
      bodies: "const exportBodies ="
    }.each do |name, first|
      pattern = name == :root ? /const previous = lockfile\?.*?const root = resolution.root;/m : /#{Regexp.escape(first)}[^\n]*/
      text = File.read(File.join(@copy, file))[pattern] or raise "missing #{name}"
      edit(file, pattern, "const t_#{name} = process.hrtime.bigint(); #{text}\nrecord('#{name}', t_#{name});")
    end
  end
end
