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
