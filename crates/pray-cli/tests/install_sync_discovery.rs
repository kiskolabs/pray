#[path = "install_network_support.rs"]
mod support;

use serde_json::Value;
use std::fs;

use support::{
    create_add_fixture, find_free_port, run_pray, spawn_server, temporary_directory,
    wait_for_server,
};

#[test]
fn sync_requires_explicit_approval_before_fetching_advertised_peers() {
    let workspace = temporary_directory("pray-sync-crawl");
    let source_repo = workspace.join("source");
    let seed_root = workspace.join("seed");
    let upstream_root = workspace.join("upstream");
    let downstream_root = workspace.join("downstream");
    fs::create_dir_all(&source_repo).expect("source workspace");
    fs::create_dir_all(&seed_root).expect("seed workspace");
    fs::create_dir_all(&upstream_root).expect("upstream workspace");
    fs::create_dir_all(&downstream_root).expect("downstream workspace");

    create_add_fixture(&source_repo);
    let add = run_pray(
        &source_repo,
        &["add", "sample/base", "--path", "packages/base"],
    );
    assert!(
        add.status.success(),
        "add failed: {}",
        String::from_utf8_lossy(&add.stderr)
    );
    let publish = run_pray(
        &source_repo,
        &[
            "publish",
            "--root",
            upstream_root.to_str().expect("upstream path"),
        ],
    );
    assert!(
        publish.status.success(),
        "publish failed: {}",
        String::from_utf8_lossy(&publish.stderr)
    );

    fs::create_dir_all(seed_root.join("v1")).expect("seed v1 workspace");
    fs::write(
        seed_root.join("v1/index.json"),
        r#"{
            "spec": "prayfile-distribution-1",
            "packages": []
        }"#,
    )
    .expect("write seed index");

    let seed_port = find_free_port();
    let seed_url = format!("http://127.0.0.1:{seed_port}");
    let mut seed_server = spawn_server(&seed_root, seed_port);
    wait_for_server(seed_port);

    let upstream_port = find_free_port();
    let upstream_url = format!("http://127.0.0.1:{upstream_port}");
    fs::write(
        seed_root.join("v1/peers.json"),
        format!(
            r#"[
                {{
                    "name": "upstream",
                    "url": "{upstream_url}",
                    "public": true
                }}
            ]"#
        ),
    )
    .expect("write seed peers");
    fs::create_dir_all(downstream_root.join("v1")).expect("downstream v1 workspace");
    fs::write(
        downstream_root.join("v1/peers.json"),
        format!(
            r#"[
                {{
                    "name": "seed",
                    "url": "{seed_url}",
                    "public": true
                }}
            ]"#
        ),
    )
    .expect("write downstream peer list");

    let mut upstream_server = spawn_server(&upstream_root, upstream_port);
    wait_for_server(upstream_port);

    let sync = run_pray(
        &workspace,
        &[
            "sync",
            "--root",
            downstream_root.to_str().expect("downstream path"),
        ],
    );
    assert!(
        sync.status.success(),
        "sync failed: {}",
        String::from_utf8_lossy(&sync.stderr)
    );
    let peers_path = downstream_root.join("v1/peers.json");
    let initially_known: Value = serde_json::from_slice(&fs::read(&peers_path).unwrap()).unwrap();
    let first_fetch = downstream_root
        .join("v1/packages/sample/base.json")
        .exists();

    fs::write(
        &peers_path,
        serde_json::json!([
            {"name":"seed", "url":seed_url, "public":true},
            {"name":"upstream", "url":upstream_url, "public":true}
        ])
        .to_string(),
    )
    .unwrap();
    let sync = run_pray(
        &workspace,
        &["sync", "--root", downstream_root.to_str().unwrap()],
    );
    let stdout = String::from_utf8_lossy(&sync.stdout);
    assert!(
        stdout.contains("Synchronized 1 package(s) from 2 peer(s); 2 known peer(s)"),
        "unexpected sync summary: {stdout}"
    );

    let downstream_index_text =
        fs::read_to_string(downstream_root.join("v1/index.json")).expect("downstream index");
    assert!(downstream_index_text.contains("sample/base"));

    let downstream_metadata_text =
        fs::read_to_string(downstream_root.join("v1/packages/sample/base.json"))
            .expect("downstream package metadata");
    let downstream_metadata: Value =
        serde_json::from_str(&downstream_metadata_text).expect("downstream metadata json");
    assert_eq!(downstream_metadata["name"], "sample/base");
    assert_eq!(
        downstream_metadata["versions"]
            .as_array()
            .expect("versions")
            .len(),
        1
    );
    let downstream_version = downstream_metadata["versions"][0].clone();
    assert_eq!(downstream_version["version"], "1.4.3");
    let artifact_path = downstream_version["artifact"]
        .as_str()
        .expect("artifact path");
    let downstream_artifact =
        fs::read(downstream_root.join(artifact_path)).expect("downstream artifact");

    let upstream_artifact_path = upstream_root.join(artifact_path);
    let upstream_artifact = fs::read(&upstream_artifact_path).expect("upstream artifact");
    assert_eq!(downstream_artifact, upstream_artifact);

    let synced_peers_text =
        fs::read_to_string(downstream_root.join("v1/peers.json")).expect("synced peers file");
    let synced_peers: Value = serde_json::from_str(&synced_peers_text).expect("synced peers json");
    let peer_urls = synced_peers
        .as_array()
        .expect("peer array")
        .iter()
        .map(|peer| peer["url"].as_str().expect("peer url").to_string())
        .collect::<std::collections::BTreeSet<_>>();
    assert_eq!(peer_urls.len(), 2);
    assert!(peer_urls.contains(&seed_url));
    assert!(peer_urls.contains(&upstream_url));

    let _ = seed_server.kill();
    let _ = seed_server.wait();
    let _ = upstream_server.kill();
    let _ = upstream_server.wait();
    assert!(!first_fetch, "an advertisement triggered a package fetch");
    assert_eq!(initially_known.as_array().unwrap().len(), 1);
    assert_eq!(initially_known[0]["url"], seed_url);
}

#[test]
fn sync_refuses_too_many_peers_before_contacting_the_first() {
    let root = temporary_directory("pray-sync-peer-limit");
    fs::create_dir_all(root.join("v1")).unwrap();
    let peers: Vec<_> = (0..=pray_core::resource_limits::MAX_FEDERATION_PEERS)
        .map(|index| {
            serde_json::json!({
                "name": format!("peer-{index}"),
                "url": format!("http://127.0.0.1:0/{index}"),
                "public": false
            })
        })
        .collect();
    fs::write(
        root.join("v1/peers.json"),
        serde_json::to_vec(&peers).unwrap(),
    )
    .unwrap();
    let sync = run_pray(&root, &["sync", "--root", "."]);
    let error = String::from_utf8_lossy(&sync.stderr);
    assert!(!sync.status.success());
    assert!(error.contains("exceeded 64 peers"), "{error}");
}
