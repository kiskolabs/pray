#[path = "support/compat.rs"]
mod compat;

use compat::{env_usize, measure, package_identity, print_measurement, write_fixture};
use pray_core::{
    manifest::parse_manifest,
    package_spec::{parse_package_spec, PackageSpec},
    paths::find_prayspec_file,
    resolve::resolve_project,
};
use std::{collections::BTreeMap, fs, hint::black_box};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let count = env_usize("PRAY_BENCH_PACKAGES", 10, false)?;
    let iterations = env_usize("PRAY_BENCH_ITERATIONS", 15, false)?;
    let warmup = env_usize("PRAY_BENCH_WARMUP", 5, true)?;
    let temp = tempfile::tempdir()?;
    let root = temp.path();
    let (manifest, input_bytes) = write_fixture(root, count)?;
    let path = root.join("Prayfile");
    let project = resolve_project(&path)?;
    assert_eq!(project.packages.len(), count);
    let mut inputs = Vec::new();
    for (index, package) in project.packages.iter().enumerate() {
        let directory = root.join(package_identity(index).1);
        let spec_path = find_prayspec_file(&directory)?;
        let text = fs::read_to_string(&spec_path)?;
        let spec = parse_package_spec(&text)?;
        assert_eq!(spec, package.spec);
        let export = directory.join("exports/a.md");
        let files = BTreeMap::from([("exports/a.md".to_string(), fs::read(&export)?)]);
        assert_eq!(
            PackageSpec::tree_hash_from_file_bytes(&files)?,
            package.tree_hash
        );
        inputs.push((directory, spec_path, export, text, files));
    }
    println!("fixture packages={count} input_bytes={input_bytes} iterations={iterations} warmup={warmup}");
    let report = |name: &str, operation: &mut dyn FnMut()| {
        print_measurement(name, &measure(iterations, warmup, operation))
    };
    report("discover", &mut || {
        for (directory, ..) in &inputs {
            black_box(find_prayspec_file(directory).unwrap());
        }
    });
    report("read", &mut || {
        black_box(fs::read(&path).unwrap());
        for (_, spec, export, ..) in &inputs {
            black_box(fs::read(spec).unwrap());
            black_box(fs::read(export).unwrap());
        }
    });
    report("parse_memory", &mut || {
        black_box(parse_manifest(&manifest).unwrap());
        for (_, _, _, text, _) in &inputs {
            black_box(parse_package_spec(text).unwrap());
        }
    });
    report("hash_memory", &mut || {
        for (_, _, _, _, files) in &inputs {
            black_box(PackageSpec::tree_hash_from_file_bytes(files).unwrap());
        }
    });
    report("resolve", &mut || {
        black_box(resolve_project(&path).unwrap());
    });
    Ok(())
}
