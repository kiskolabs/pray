use std::{env, fs, path::Path, time::Instant};

pub(super) struct Measurement {
    p50: f64,
    p95: f64,
}

pub(super) fn measure(
    iterations: usize,
    warmup: usize,
    mut operation: impl FnMut(),
) -> Measurement {
    for _ in 0..warmup {
        operation();
    }
    let mut samples: Vec<f64> = (0..iterations)
        .map(|_| {
            let started = Instant::now();
            operation();
            started.elapsed().as_nanos() as f64 / 1_000.0
        })
        .collect();
    samples.sort_by(f64::total_cmp);
    let middle = iterations / 2;
    let p50 = if iterations.is_multiple_of(2) {
        (samples[middle - 1] + samples[middle]) / 2.0
    } else {
        samples[middle]
    };
    Measurement {
        p50,
        p95: samples[(iterations as f64 * 0.95).ceil() as usize - 1],
    }
}

pub(super) fn print_measurement(name: &str, measurement: &Measurement) {
    println!(
        "{name} p50_us={:.2} p95_us={:.2} ops_s={:.0}",
        measurement.p50,
        measurement.p95,
        1_000_000.0 / measurement.p50
    );
}

pub(super) fn package_identity(index: usize) -> (String, String) {
    if index == 0 {
        return ("sample/base".to_string(), "packages/base".to_string());
    }
    (
        format!("sample/pkg-{index:04}"),
        format!("packages/pkg-{index:04}"),
    )
}

fn build_prayspec(name: &str) -> String {
    if env::var("PRAY_BENCH_INPUTS").as_deref() == Ok("1") {
        return include_str!("../../../../testdata/shared/inputs/pressure.prayspec")
            .replace("sample/base", name);
    }
    format!(
        "Package::Specification.new do |spec|\n  spec.name = \"{name}\"\n  spec.version = \"1.0.0\"\n  spec.files = [\"exports/a.md\"]\n  spec.exports = {{ \"a\" => {{ type: \"fragment\", path: \"exports/a.md\" }} }}\nend\n"
    )
}

pub(super) fn write_fixture(root: &Path, package_count: usize) -> std::io::Result<(String, usize)> {
    let mut manifest = String::from("prayfile \"1\"\ncompose \"A.md\" do\n");
    let mut input_bytes = 0;
    let body = if env::var("PRAY_BENCH_INPUTS").as_deref() == Ok("1") {
        include_str!("../../../../testdata/shared/inputs/pressure.txt")
    } else {
        "A\n"
    };
    for index in 0..package_count {
        let (name, path) = package_identity(index);
        manifest.push_str(&format!("  pray \"{name}\", path: \"{path}\"\n"));
        let prayspec = build_prayspec(&name);
        fs::create_dir_all(root.join(&path).join("exports"))?;
        fs::write(root.join(&path).join("package.prayspec"), &prayspec)?;
        fs::write(root.join(&path).join("exports/a.md"), body)?;
        input_bytes += prayspec.len() + body.len();
    }
    manifest.push_str("end\n");
    input_bytes += manifest.len();
    fs::write(root.join("Prayfile"), &manifest)?;
    Ok((manifest, input_bytes))
}

pub(super) fn env_usize(name: &str, default: usize, allow_zero: bool) -> Result<usize, String> {
    let value = env::var(name).map_or(Ok(default), |text| {
        text.parse::<usize>()
            .map_err(|error| format!("{name}: {error}"))
    })?;
    if !allow_zero && value == 0 {
        return Err(format!("{name} must be positive"));
    }
    Ok(value)
}
