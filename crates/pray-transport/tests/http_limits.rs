use pray_transport::{
    HttpConfig, HttpTransport, PeerConfig, SyncDirection, TransportAdapter, TrustLevel,
};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;

async fn fetch_index(response: &str) -> String {
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let peer = PeerConfig {
        name: "local".into(),
        transport: "http".into(),
        url: Some(format!("http://{}", listener.local_addr().unwrap())),
        trust: TrustLevel::Full,
        direction: SyncDirection::Pull,
        config: serde_json::json!({}),
    };
    let transport = HttpTransport::new(HttpConfig::default()).unwrap();
    let serve = async {
        let (mut socket, _) = listener.accept().await.unwrap();
        socket.read_exact(&mut [0; 4]).await.unwrap();
        socket.write_all(response.as_bytes()).await.unwrap();
        drop(listener);
    };
    let (_, fetched) = tokio::join!(serve, transport.fetch_index(&peer, None));
    fetched.unwrap_err().to_string()
}

#[tokio::test]
async fn rejects_redirects_before_requesting_a_new_location() {
    let error =
        fetch_index("HTTP/1.1 302 Found\r\nLocation: /other\r\nContent-Length: 0\r\n\r\n").await;
    assert!(error.contains("302"), "{error}");
}

#[tokio::test]
async fn refuses_oversized_federation_metadata_before_decoding() {
    let limit = pray_core::resource_limits::MAX_HTTP_RESPONSE_BYTES;
    let error = fetch_index(&format!(
        "HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n",
        limit + 1
    ))
    .await;
    assert!(error.contains(&limit.to_string()), "{error}");
}
