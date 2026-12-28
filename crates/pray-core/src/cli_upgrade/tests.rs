use super::*;
use crate::hashing::sha256_hex;
use flate2::write::GzEncoder;
use flate2::Compression;
use std::fs;
use std::io::Write;
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};
use tar::{Builder, Header};

fn temporary_directory(prefix: &str) -> PathBuf {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .expect("clock")
        .as_nanos();
    let root = std::env::temp_dir().join(format!("pray-cli-upgrade-{prefix}-{nanos}"));
    fs::create_dir_all(&root).expect("temp dir");
    root
}

fn tar_gz_with_file(name: &str, contents: &[u8]) -> Vec<u8> {
    let mut tar_bytes = Vec::new();
    {
        let mut builder = Builder::new(&mut tar_bytes);
        let mut header = Header::new_gnu();
        header.set_size(contents.len() as u64);
        header.set_mode(0o755);
        header.set_cksum();
        builder
            .append_data(&mut header, name, contents)
            .expect("append");
        builder.finish().expect("finish");
    }
    let mut encoded = Vec::new();
    {
        let mut encoder = GzEncoder::new(&mut encoded, Compression::default());
        encoder.write_all(&tar_bytes).expect("gzip");
        encoder.finish().expect("gzip finish");
    }
    encoded
}

#[test]
fn verify_archive_bytes_rejects_digest_mismatch() {
    let bytes = b"payload";
    let error = verify_archive_bytes(bytes, &sha256_hex(b"other"), Some(bytes.len() as u64))
        .expect_err("digest");
    assert!(error.to_string().contains("sha256 mismatch"));
}

#[test]
fn parse_sha256_sidecar_reads_first_token() {
    let digest =
        parse_sha256_sidecar(&format!("{}  pray-1.0.0.tar.gz\n", "a".repeat(64))).expect("sidecar");
    assert_eq!(digest, "a".repeat(64));
}

#[test]
fn extract_rejects_path_escape_via_zip_parent_segment() {
    use std::io::Cursor;
    use zip::write::SimpleFileOptions;
    use zip::ZipWriter;

    let root = temporary_directory("escape");
    let mut cursor = Cursor::new(Vec::new());
    {
        let mut zip = ZipWriter::new(&mut cursor);
        zip.start_file("../escape-bin", SimpleFileOptions::default())
            .expect("start");
        zip.write_all(b"evil").expect("write");
        zip.finish().expect("finish");
    }
    let bytes = cursor.into_inner();
    let error = extract_release_archive(&bytes, ArchiveKind::Zip, &root).expect_err("escape");
    let message = error.to_string();
    assert!(
        message.contains("escapes") || message.contains("staging"),
        "{message}"
    );
    let _ = fs::remove_dir_all(&root);
}

#[test]
fn extract_and_find_executable() {
    let root = temporary_directory("extract");
    let bytes = tar_gz_with_file("pray", b"#!/bin/sh\n");
    extract_release_archive(&bytes, ArchiveKind::TarGz, &root).expect("extract");
    let staged = find_staged_executable(&root, "pray").expect("find");
    assert_eq!(fs::read(&staged).expect("read"), b"#!/bin/sh\n");
    let _ = fs::remove_dir_all(&root);
}

#[test]
fn replace_executable_swaps_file() {
    let root = temporary_directory("replace");
    let installed = root.join("pray");
    let staged = root.join("staged");
    fs::write(&installed, b"old").expect("old");
    fs::write(&staged, b"new").expect("new");
    replace_executable(&installed, &staged).expect("replace");
    assert_eq!(fs::read(&installed).expect("read"), b"new");
    assert!(!root.join("pray.pray-previous").exists());
    let _ = fs::remove_dir_all(&root);
}

#[test]
fn replacement_preserves_interrupted_upgrades_and_non_files() {
    let root = temporary_directory("interrupted");
    let installed = root.join("pray");
    let staged = root.join("staged");
    let pending = root.join("pray.pray-next");
    let previous = root.join("pray.pray-previous");
    fs::write(&staged, b"new").unwrap();
    fs::write(&pending, b"busy").unwrap();
    fs::write(&previous, b"recoverable").unwrap();
    assert!(replace_executable(&installed, &staged).is_err());
    assert_eq!(fs::read(&previous).unwrap(), b"recoverable");
    assert_eq!(fs::read(&pending).unwrap(), b"busy");
    fs::remove_file(pending).unwrap();
    fs::create_dir(&installed).unwrap();
    assert!(replace_executable(&installed, &staged).is_err());
    assert!(installed.is_dir());
    fs::remove_dir_all(root).unwrap();
}

#[test]
fn origin_selects_platform_asset() {
    let body = r#"{
      "format": 1,
      "version": "1.28.0",
      "assets": [{
        "platform": "universal-apple-darwin",
        "file": "pray-1.28.0-universal-apple-darwin.tar.gz",
        "bytes": 12,
        "sha256": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
        "executable": "pray"
      }]
    }"#;
    let manifest = parse_release_manifest(body).expect("manifest");
    let asset = select_manifest_asset(&manifest, Some("universal-apple-darwin")).expect("asset");
    assert_eq!(asset.file, "pray-1.28.0-universal-apple-darwin.tar.gz");
    assert!(select_manifest_asset(&manifest, Some("x86_64-unknown-linux-gnu")).is_none());
}

#[test]
fn github_selects_archive_and_checksum() {
    let body = r#"{
      "tag_name": "v1.28.0",
      "assets": [
        {
          "name": "pray-1.28.0-x86_64-unknown-linux-gnu.tar.gz",
          "size": 10,
          "browser_download_url": "https://github.com/kiskolabs/pray/releases/download/v1.28.0/pray-1.28.0-x86_64-unknown-linux-gnu.tar.gz"
        },
        {
          "name": "pray-1.28.0-x86_64-unknown-linux-gnu.tar.gz.sha256",
          "size": 80,
          "browser_download_url": "https://github.com/kiskolabs/pray/releases/download/v1.28.0/pray-1.28.0-x86_64-unknown-linux-gnu.tar.gz.sha256"
        }
      ]
    }"#;
    let release = parse_github_release_document(body).expect("release");
    let (archive, checksum) =
        select_github_release_asset(&release, Some("x86_64-unknown-linux-gnu")).expect("pair");
    assert!(archive.name.ends_with(".tar.gz"));
    assert!(checksum.name.ends_with(".sha256"));
}

#[test]
fn same_https_origin_compares_host() {
    assert!(same_https_origin(
        "https://pray.kisko.dev",
        "https://pray.kisko.dev/releases/index.json"
    ));
    assert!(!same_https_origin(
        "https://pray.kisko.dev",
        "https://evil.example/releases/index.json"
    ));
}

#[test]
fn latest_index_version_reads_first_entry() {
    let index = parse_release_index(
        r#"{"format":1,"releases":[{"version":"1.28.0","published_at":"2026-01-01T00:00:00Z"},{"version":"1.27.1"}]}"#,
    )
    .expect("index");
    assert_eq!(latest_index_version(&index), Some("1.28.0"));
}

#[test]
fn rejects_ambiguous_platforms_and_invalid_asset_paths() {
    let asset = serde_json::json!({"platform":"universal-apple-darwin","file":"archive.tar.gz",
        "executable":"pray","sha256":"a".repeat(64),"bytes":10});
    let mut doc = serde_json::json!({"format":1,"version":"2.0.0","commit":"a".repeat(40),"assets":[asset.clone(),asset]});
    assert!(parse_release_manifest(&doc.to_string()).is_err());
    doc["assets"].as_array_mut().unwrap().pop();
    for field in ["file", "executable"] {
        let mut bad = doc.clone();
        bad["assets"][0][field] = "../other".into();
        assert!(parse_release_manifest(&bad.to_string()).is_err());
    }
}

#[test]
fn signed_origin_binds_bytes_publisher_and_version() {
    use base64::{engine::general_purpose::STANDARD, Engine as _};
    use ed25519_dalek::{Signer, SigningKey};
    let signing = SigningKey::from_bytes(&[7; 32]);
    let key = STANDARD.encode(signing.verifying_key().as_bytes());
    let other = STANDARD.encode(SigningKey::from_bytes(&[8; 32]).verifying_key().as_bytes());
    let version = env!("CARGO_PKG_VERSION");
    let mut next = semver::Version::parse(version).unwrap();
    next.patch += 1;
    let body =
        serde_json::json!({"format":1,"version":version,"commit":"3".repeat(40),"assets":[]})
            .to_string();
    let sig = STANDARD.encode(signing.sign(body.as_bytes()).to_bytes());
    assert!(verified_manifest(&body, &sig, &key, version).is_ok());
    assert!(verified_manifest(&body, &sig, &other, version).is_err());
    let rotated = SigningKey::from_bytes(&[8; 32]);
    let replacement = STANDARD.encode(rotated.sign(body.as_bytes()).to_bytes());
    assert!(verified_manifest(&body, &replacement, &other, version).is_ok());
    assert!(verified_manifest(&body, &replacement, &key, version).is_err());
    assert!(verified_manifest(&format!("{body} "), &sig, &key, version).is_err());
    assert!(verified_manifest(&body, "", &key, version).is_err());
    assert!(verified_manifest(&body, &sig, &key, &next.to_string()).is_err());
    assert!(check_upgrade_version("0.1.0").is_err());
    assert!(check_upgrade_version("invalid").is_err());
}

#[test]
fn staged_executable_must_be_unique_and_inside_archive() {
    let root = temporary_directory("staged");
    fs::create_dir(root.join("sub")).unwrap();
    fs::write(root.join("pray"), b"one").unwrap();
    fs::write(root.join("sub/pray"), b"two").unwrap();
    assert!(find_staged_executable(&root, "pray").is_err());
    assert!(find_staged_executable(&root.join("sub"), "../pray").is_err());
    fs::remove_dir_all(root).unwrap();
}

#[test]
fn rejects_staged_release_with_mismatched_metadata_or_platform() {
    let dir = temporary_directory("identity");
    let staged = dir.join("pray");
    let commit = "b".repeat(40);
    fs::write(&staged, b"not an executable").unwrap();
    fs::write(dir.join("VERSION"), "2.0.0\n").unwrap();
    fs::write(dir.join("SOURCE_COMMIT"), &commit).unwrap();
    let check =
        |version, sha| verify_staged_release(&staged, "x86_64-unknown-linux-gnu", version, sha);
    assert!(check("2.0.0", Some(commit.as_str())).is_err());
    let mut elf = [0u8; 64];
    elf[..6].copy_from_slice(b"\x7fELF\x02\x01");
    elf[18] = 62;
    fs::write(&staged, elf).unwrap();
    check("2.0.0", Some(commit.as_str())).unwrap();
    assert!(check("2.1.0", Some(commit.as_str())).is_err());
    assert!(check("2.0.0", Some("wrong")).is_err());
    assert!(verify_staged_release(&staged, "x86_64-pc-windows-msvc", "2.0.0", None).is_err());
    let mut pe = [0; 128];
    pe[..2].copy_from_slice(b"MZ");
    pe[60] = 64;
    pe[64..70].copy_from_slice(b"PE\0\0\x64\x86");
    fs::write(&staged, pe).unwrap();
    verify_staged_release(&staged, "x86_64-pc-windows-msvc", "2.0.0", None).unwrap();
    let mut fat = [0; 64];
    fat[..8].copy_from_slice(b"\xca\xfe\xba\xbe\0\0\0\x02");
    fat[8..12].copy_from_slice(b"\x01\0\0\x07");
    fat[28..32].copy_from_slice(b"\x01\0\0\x0c");
    fs::write(&staged, fat).unwrap();
    verify_staged_release(&staged, "universal-apple-darwin", "2.0.0", None).unwrap();
    fs::remove_dir_all(dir).unwrap();
}
