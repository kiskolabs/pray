use pray_transport::{PeerConfig, SyncDirection, TransportRegistry, TrustLevel};
use serde_json::json;

#[test]
fn rejects_malformed_settings_without_resetting_valid_siblings() {
    let registry = TransportRegistry::new();
    for transport in ["http", "federation", "p2p", "torrent"] {
        if !registry.has_transport(transport) {
            continue;
        }
        let mut peer = PeerConfig {
            name: "test".into(),
            transport: transport.into(),
            url: None,
            trust: TrustLevel::Full,
            direction: SyncDirection::Pull,
            config: json!({}),
        };
        assert!(registry.create(&peer).is_ok());
        for (timeout, valid) in [(json!(30), true), (json!(-1), false), (json!("30"), false)] {
            let http = json!({"headers":{"Accept":"application/json"},"timeout_secs":timeout});
            peer.config = if transport == "http" {
                http
            } else {
                json!({"http":http})
            };
            assert_eq!(
                registry.create(&peer).is_ok(),
                valid,
                "{transport} {timeout}"
            );
        }
    }
}

#[test]
fn rejects_invalid_default_headers_without_exposing_values() {
    use pray_transport::http::{HttpConfig, HttpTransport};
    for (name, value) in [("bad key", "example"), ("X-Example", "example\n")] {
        let config = HttpConfig {
            headers: [(name.to_owned(), value.to_owned())].into(),
            ..HttpConfig::default()
        };
        let Err(error) = HttpTransport::new(config) else {
            panic!("invalid header accepted")
        };
        assert!(!error.to_string().contains("example"));
    }
}
