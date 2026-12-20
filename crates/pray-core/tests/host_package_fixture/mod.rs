use std::fs;
use std::path::{Path, PathBuf};

pub fn unique_temp_dir(label: &str) -> PathBuf {
    let mut random = [0; 16];
    getrandom::fill(&mut random).expect("random fixture name");
    let path = std::env::temp_dir().join(format!("{label}-{:032x}", u128::from_be_bytes(random)));
    fs::create_dir(&path).expect("new temp dir");
    path
}

pub fn write_host_prayer(install_root: &Path, source_handle: &str, prayer_name: &str) {
    let prayer_dir = install_root.join("prayers").join(prayer_name);
    fs::create_dir_all(prayer_dir.join("exports")).expect("dirs");
    let spec_name = format!("{prayer_name}.prayspec");
    fs::write(
        prayer_dir.join(&spec_name),
        format!(
            r#"Package::Specification.new do |spec|
  spec.name = "{source_handle}/{prayer_name}"
  spec.files = ["README.md", "exports/{prayer_name}.md"]
  spec.exports = {{
    "{prayer_name}" => {{
      type: "fragment",
      path: "exports/{prayer_name}.md"
    }}
  }}
end
"#
        ),
    )
    .expect("prayspec");
    fs::write(prayer_dir.join("README.md"), "readme\n").expect("readme");
    fs::write(
        prayer_dir.join("exports").join(format!("{prayer_name}.md")),
        format!("# {prayer_name}\n"),
    )
    .expect("export");
}
