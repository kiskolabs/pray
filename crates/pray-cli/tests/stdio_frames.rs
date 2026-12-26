#![cfg(feature = "auth")]

#[path = "install_support.rs"]
mod support;
use pray_core::ssh_rpc::{read_frame, write_frame, RpcRequest, RpcResponse};
use std::fs;
use std::io::Write;
use std::path::Path;
use std::process::{Command, Output, Stdio};

fn serve(root: &Path, input: &[u8]) -> Output {
    let mut child = Command::new(env!("CARGO_BIN_EXE_pray"))
        .args(["serve", "--stdio", "--root", "."])
        .current_dir(root)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    child.stdin.take().unwrap().write_all(input).unwrap();
    child.wait_with_output().unwrap()
}

#[test]
fn accepts_eof_only_between_complete_frames() {
    let root = support::temporary_directory("pray-stdio-eof");
    let mut valid = vec![];
    let request = RpcRequest::new("test", "federation.discovery", serde_json::json!({}));
    write_frame(&mut valid, &serde_json::to_vec(&request).unwrap()).unwrap();
    for prefix in [vec![], valid] {
        assert!(serve(&root, &prefix).status.success());
        for length in 1..=4 {
            let mut input = prefix.clone();
            input.extend_from_slice(&1u32.to_be_bytes()[..length]);
            assert_eq!(
                serve(&root, &input).status.code(),
                Some(1),
                "header length {length}"
            );
        }
    }
}

#[test]
fn sync_cursor_filters_without_losing_frame_alignment() {
    let root = support::temporary_directory("pray-stdio-index");
    fs::create_dir_all(root.join("v1/packages/sample")).unwrap();
    fs::write(
        root.join("v1/index.json"),
        r#"{"spec":"prayfile-distribution-1","packages":["sample/demo"]}"#,
    )
    .unwrap();
    fs::write(
        root.join("v1/packages/sample/demo.json"),
        r#"{"name":"sample/demo","versions":[{"version":"1.0.0","artifact":"mock","published_at":42}]}"#,
    )
    .unwrap();
    let mut input = Vec::new();
    for since in [None, Some(-1), Some(0), Some(41), Some(42), Some(i64::MAX)] {
        let mut params = serde_json::json!({});
        if let Some(value) = since {
            params["since"] = value.into();
        }
        let request = RpcRequest::new("test", "sync.index", params);
        write_frame(&mut input, &serde_json::to_vec(&request).unwrap()).unwrap();
    }
    for replay in [42, 43] {
        let request = RpcRequest::new(
            "test",
            "sync.index",
            serde_json::json!({"replay_from": replay}),
        );
        write_frame(&mut input, &serde_json::to_vec(&request).unwrap()).unwrap();
    }
    let output = serve(&root, &input);
    assert!(output.status.success());
    let mut responses = output.stdout.as_slice();
    for count in [
        Some(1),
        None,
        Some(1),
        Some(1),
        Some(0),
        Some(0),
        Some(1),
        Some(0),
    ] {
        let response: RpcResponse =
            serde_json::from_slice(&read_frame(&mut responses).unwrap()).unwrap();
        if let Some(expected) = count {
            assert_eq!(response.status, 200);
            assert_eq!(response.body["sync_version"], 42);
            assert_eq!(
                response.body["packages"].as_array().unwrap().len(),
                expected
            );
        } else {
            assert_eq!(response.status, 400);
        }
    }
    assert!(responses.is_empty());

    fs::write(
        root.join("v1/index.json"),
        r#"{"spec":"prayfile-distribution-1","packages":["demo"]}"#,
    )
    .unwrap();
    fs::rename(
        root.join("v1/packages/sample/demo.json"),
        root.join("v1/packages/demo.json"),
    )
    .unwrap();
    let output = serve(&root, &input);
    let response: RpcResponse =
        serde_json::from_slice(&read_frame(&mut output.stdout.as_slice()).unwrap()).unwrap();
    assert_ne!(response.status, 200);
}
