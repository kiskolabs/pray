use reqwest::{blocking::Client, Certificate};
use std::io::Read;
use std::time::Duration;

fn main() {
    let port: u16 = std::env::args().nth(1).unwrap().parse().unwrap();
    let mut der = Vec::new();
    std::io::stdin().read_to_end(&mut der).unwrap();
    let client = Client::builder()
        .no_proxy()
        .timeout(Duration::from_secs(8))
        .tls_certs_merge([Certificate::from_der(&der).unwrap()])
        .build()
        .unwrap();
    for _ in 0..2 {
        let response = client
            .get(format!("https://127.0.0.1:{port}"))
            .send()
            .unwrap();
        assert_eq!(response.text().unwrap(), "ok");
    }
}
