use super::*;
use std::io::Write;
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};
use tar::{Builder, Header};

fn temporary_directory(prefix: &str) -> PathBuf {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .expect("clock")
        .as_nanos();
    let path = std::env::temp_dir().join(format!("{prefix}-{nanos}"));
    fs::create_dir_all(&path).expect("temp dir");
    path
}

fn pack_praypkg(entries: &[(&str, &[u8])]) -> Vec<u8> {
    let mut tar_bytes = Vec::new();
    {
        let mut builder = Builder::new(&mut tar_bytes);
        for (path, contents) in entries {
            let mut header = Header::new_gnu();
            header.set_size(contents.len() as u64);
            header.set_mode(0o644);
            header.set_cksum();
            builder
                .append_data(&mut header, path, *contents)
                .expect("append tar entry");
        }
        builder.finish().expect("finish tar");
    }
    compress_zstd(&tar_bytes)
}

fn pack_praypkg_with_raw_path(path: &str, contents: &[u8]) -> Vec<u8> {
    let mut tar_bytes = Vec::new();
    {
        let mut builder = Builder::new(&mut tar_bytes);
        let mut header = Header::new_gnu();
        let path_bytes = path.as_bytes();
        let gnu = header.as_gnu_mut().expect("gnu header");
        assert!(path_bytes.len() < gnu.name.len());
        gnu.name = [0; 100];
        gnu.name[..path_bytes.len()].copy_from_slice(path_bytes);
        header.set_entry_type(tar::EntryType::Regular);
        header.set_size(contents.len() as u64);
        header.set_mode(0o644);
        header.set_cksum();
        builder.append(&header, contents).expect("append raw path");
        builder.finish().expect("finish tar");
    }
    compress_zstd(&tar_bytes)
}

fn compress_zstd(tar_bytes: &[u8]) -> Vec<u8> {
    let mut encoded = Vec::new();
    let mut encoder = zstd::stream::write::Encoder::new(&mut encoded, 0).expect("zstd");
    encoder.write_all(tar_bytes).expect("write zstd");
    encoder.finish().expect("finish zstd");
    encoded
}

#[test]
fn decompression_limit_includes_bytes_after_tar_termination() {
    let output = temporary_directory("pray-expansion");
    let frame = compress_zstd(&vec![0; 1024 * 1024]);
    let mut archive = frame.repeat(MAX_ARCHIVE_TOTAL_BYTES as usize / (1024 * 1024));
    unpack_praypkg(&archive, &output).expect("exact limit");
    archive.extend(compress_zstd(&[0]));
    let error = unpack_praypkg(&archive, &output).expect_err("one byte over");
    assert!(error.to_string().contains("exceeds"), "{error}");
    assert!(fs::read_dir(&output).unwrap().next().is_none());
    fs::remove_dir(output).unwrap();
}

#[test]
fn rejects_sparse_entries_before_creating_the_file() {
    use base64::{engine::general_purpose::STANDARD, Engine};
    let fixtures: std::collections::BTreeMap<String, String> = serde_json::from_str(
        &fs::read_to_string(
            Path::new(env!("CARGO_MANIFEST_DIR"))
                .join("../../testdata/shared/archives/sparse.json"),
        )
        .unwrap(),
    )
    .unwrap();
    for (format, encoded) in fixtures {
        let output = temporary_directory("pray-sparse");
        let result = unpack_praypkg(&STANDARD.decode(encoded).unwrap(), &output);
        assert!(result.is_err(), "{format}");
        assert!(!output.join("file").exists(), "{format}");
        fs::remove_dir(output).unwrap();
    }
}

#[test]
fn missing_tar_end_marker_is_not_a_complete_archive() {
    let archive = pack_praypkg(&[("a", b"first")]);
    let raw = zstd::decode_all(archive.as_slice()).unwrap();
    let data = &raw[..1024];
    assert!(!archive_matches_prayspec(
        &compress_zstd(data),
        Path::new("a"),
        b"first"
    ));
    assert!(archive_matches_prayspec(
        &compress_zstd(&raw[..1536]),
        Path::new("a"),
        b"first"
    ));
}

#[test]
fn damaged_compressed_tail_is_not_a_complete_archive() {
    let output = temporary_directory("pray-truncated");
    let mut archive = compress_zstd(&[0; 1024]);
    archive.extend_from_slice(b"broken frame");
    assert!(matches!(
        unpack_praypkg(&archive, &output),
        Err(PrayError::Integrity(_))
    ));
    fs::remove_dir(output).unwrap();
}

#[test]
fn unpack_praypkg_rejects_parent_directory_escape() {
    let artifact = pack_praypkg_with_raw_path("../escape.md", b"owned\n");
    let output = temporary_directory("pray-archive-escape");
    let error = unpack_praypkg(&artifact, &output).expect_err("escape");
    assert!(
        error.to_string().contains("escapes package root"),
        "unexpected error: {error}"
    );
}

#[test]
fn unpack_praypkg_accepts_nested_relative_file() {
    let artifact = pack_praypkg(&[("exports/guidance.md", b"safe\n")]);
    let output = temporary_directory("pray-archive-ok");
    unpack_praypkg(&artifact, &output).expect("safe unpack");
    let text = fs::read_to_string(output.join("exports/guidance.md")).expect("read");
    assert_eq!(text, "safe\n");
}

#[test]
fn unpack_praypkg_rejects_oversized_compressed_artifact() {
    let oversized = vec![0u8; (MAX_ARCHIVE_TOTAL_BYTES as usize) + 1];
    let output = temporary_directory("pray-archive-oversize");
    let error = unpack_praypkg(&oversized, &output).expect_err("oversize");
    assert!(
        error.to_string().contains("exceeds"),
        "unexpected error: {error}"
    );
}

#[test]
fn unpack_praypkg_rejects_duplicate_archive_path() {
    let artifact = pack_praypkg(&[("rules.md", b"first\n"), ("rules.md", b"second\n")]);
    let output = temporary_directory("pray-archive-duplicate");
    let error = unpack_praypkg(&artifact, &output).expect_err("duplicate");
    assert!(
        error.to_string().contains("duplicate package archive path"),
        "unexpected error: {error}"
    );
}

#[test]
fn unpack_praypkg_rejects_aliased_duplicate_archive_path() {
    let artifact = pack_praypkg(&[("./rules.md", b"first\n"), ("rules.md", b"second\n")]);
    let output = temporary_directory("pray-archive-alias");
    let error = unpack_praypkg(&artifact, &output).expect_err("alias");
    assert!(
        error.to_string().contains("duplicate package archive path"),
        "unexpected error: {error}"
    );
}
