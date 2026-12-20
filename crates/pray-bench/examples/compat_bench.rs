use pray_bench::{cpu_time_nanos, peak_rss_bytes};
use pray_core::embed::{
    build_lockfile, parse_manifest, render_project, resolve_project, serialize_lockfile,
};
use pray_core::hashing::sha256_prefixed;
use std::{hint::black_box, time::Instant};

#[path = "support/compat.rs"]
mod compat;
use compat::{env_usize, measure, print_measurement, write_fixture};

const DEFAULT_ITERATIONS: usize = 500;
const DEFAULT_WARMUP: usize = 20;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let iterations = env_usize("PRAY_BENCH_ITERATIONS", DEFAULT_ITERATIONS, false)?;
    let warmup = env_usize("PRAY_BENCH_WARMUP", DEFAULT_WARMUP, true)?;
    let package_count = env_usize("PRAY_BENCH_PACKAGES", 1, false)?;
    let temp = tempfile::tempdir()?;
    let root = temp.path();
    let (manifest, input_bytes) = write_fixture(root, package_count)?;
    let manifest_path = root.join("Prayfile");
    let project = resolve_project(&manifest_path)?;
    let rendered = render_project(&project)?;
    let benchmark_started = Instant::now();
    let cpu_started = cpu_time_nanos();
    let parse = measure(iterations, warmup, || {
        black_box(parse_manifest(black_box(&manifest)).expect("parse"));
    });
    let resolve = measure(iterations, warmup, || {
        black_box(resolve_project(black_box(&manifest_path)).expect("resolve"));
    });
    let render = measure(iterations, warmup, || {
        black_box(render_project(black_box(&project)).expect("render"));
    });
    let lock = measure(iterations, warmup, || {
        let lockfile = build_lockfile(
            project.manifest_hash.clone(),
            project.environment.clone(),
            &project.project_root,
            &project.manifest.sources,
            &project.manifest.targets,
            &rendered,
            &project.packages,
            &project.source_revisions,
            &project.source_host_keys,
        );
        black_box(serialize_lockfile(&lockfile).expect("lock"));
    });
    print_measurement("parse", &parse);
    print_measurement("resolve", &resolve);
    print_measurement("render", &render);
    print_measurement("lock", &lock);
    let rendered_bytes = rendered
        .iter()
        .map(|target| target.content.as_str())
        .collect::<String>();
    println!(
        "fixture packages={package_count} input_bytes={input_bytes} output_bytes={} output_sha256={}",
        rendered_bytes.len(),
        sha256_prefixed(rendered_bytes.as_bytes())
    );
    let cpu_nanos = cpu_time_nanos()
        .zip(cpu_started)
        .map(|(finished, started)| finished.saturating_sub(started))
        .unwrap_or_default();
    println!(
        "resources wall_ms={:.2} cpu_ms={:.2} peak_rss_bytes={} iterations={iterations} warmup={warmup}",
        benchmark_started.elapsed().as_secs_f64() * 1_000.0,
        cpu_nanos as f64 / 1_000_000.0,
        peak_rss_bytes().unwrap_or_default()
    );
    Ok(())
}
