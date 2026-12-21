#![cfg(target_os = "macos")]

use base64::{engine::general_purpose::STANDARD, Engine};
use reqwest::{blocking::Client, Certificate};
use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};
use std::time::Duration;

#[test]
fn platform_trust_checks_local_certificate_chain_dates_and_name() {
    let mut server = Command::new("ruby")
        .arg(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/tests/support/platform_trust.rb"
        ))
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let mut lines = BufReader::new(server.stdout.take().unwrap()).lines();
    let port: u16 = lines.next().unwrap().unwrap().parse().unwrap();
    let der = STANDARD.decode(lines.next().unwrap().unwrap()).unwrap();
    let url = format!("https://127.0.0.1:{port}");
    let builder = || Client::builder().no_proxy().timeout(Duration::from_secs(8));
    let ordinary = builder().build().unwrap();
    let trusted = builder()
        .tls_certs_merge([Certificate::from_der(&der).unwrap()])
        .build()
        .unwrap();

    for (case, client) in [
        ("untrusted", &ordinary),
        ("valid", &trusted),
        ("expired", &trusted),
        ("wrong host", &trusted),
        ("valid", &trusted),
    ] {
        let response = client.get(&url).send();
        if case == "valid" {
            assert_eq!(response.unwrap().text().unwrap(), "ok");
        } else {
            let error = response.unwrap_err();
            assert!(
                error.is_connect() && !error.is_timeout(),
                "{case}: {error:?}"
            );
        }
    }
    assert!(server.wait().unwrap().success());
}
