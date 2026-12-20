use crate::auth_session_store::{persist_session, SessionFile};
use base64::{engine::general_purpose::STANDARD, Engine as _};
use ed25519_dalek::{Signer, SigningKey};
use pray_core::auth::{
    AuthPasskeyChallengeRequest, AuthPasskeyChallengeResponse, AuthPasskeyLoginRequest,
    AuthPasskeyLoginResponse,
};
use pray_core::{PrayError, PrayResult};
use serde::{Deserialize, Serialize};
use std::fs;
use std::io::{Read, Write};
use std::net::TcpStream;
use std::path::Path;

pub use crate::auth_session_store::{current_signer, current_signer_fingerprint};

pub fn login_with_passkey(
    server_url: &str,
    credential_id: &str,
    private_key_path: &Path,
    session_root: &Path,
) -> PrayResult<SessionFile> {
    let challenge: AuthPasskeyChallengeResponse = post_json(
        &format!(
            "{}/v1/auth/passkeys/challenge",
            trim_trailing_slash(server_url)
        ),
        &AuthPasskeyChallengeRequest {
            credential_id: credential_id.to_string(),
        },
    )?;
    let private_key_bytes = fs::read(private_key_path)?;
    let seed: [u8; 32] = private_key_bytes.as_slice().try_into().map_err(|_| {
        PrayError::Unsupported("passkey private key must be 32 raw bytes".to_string())
    })?;
    let signing_key = SigningKey::from_bytes(&seed);
    let signature = STANDARD.encode(signing_key.sign(challenge.challenge.as_bytes()).to_bytes());
    let response: AuthPasskeyLoginResponse = post_json(
        &format!("{}/v1/auth/passkeys/login", trim_trailing_slash(server_url)),
        &AuthPasskeyLoginRequest {
            credential_id: credential_id.to_string(),
            challenge_id: challenge.challenge_id,
            signature,
        },
    )?;
    persist_session(
        session_root,
        SessionFile {
            server_url: server_url.to_string(),
            email: response.email,
            token: response.token,
            kind: "passkey".to_string(),
            signer_fingerprint: None,
        },
    )
}

#[cfg(unix)]
#[path = "auth_ssh_agent.rs"]
mod ssh_agent;
#[cfg(unix)]
pub use ssh_agent::login_with_ssh_agent;

#[cfg(not(unix))]
pub fn login_with_ssh_agent(_: &str, _: &Path, _: &Path) -> PrayResult<SessionFile> {
    Err(PrayError::Unsupported(
        "SSH agent login requires a Unix socket. Use a passkey on this platform.".into(),
    ))
}

fn post_json<Request, Response>(url: &str, body: &Request) -> PrayResult<Response>
where
    Request: Serialize,
    Response: for<'de> Deserialize<'de>,
{
    let (host_port, path) = split_http_url(url)?;
    let mut stream = TcpStream::connect((&host_port.0[..], host_port.1))
        .map_err(|error| PrayError::Network(error.to_string()))?;
    let _ = stream.set_read_timeout(Some(std::time::Duration::from_secs(30)));
    let _ = stream.set_write_timeout(Some(std::time::Duration::from_secs(30)));
    let body_text =
        serde_json::to_string(body).map_err(|error| PrayError::Manifest(error.to_string()))?;
    write!(
        stream,
        "POST {} HTTP/1.1\r\nHost: {}:{}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
        path,
        host_port.0,
        host_port.1,
        body_text.len(),
        body_text
    )
    .map_err(|error| PrayError::Network(error.to_string()))?;
    let mut response = String::new();
    stream
        .read_to_string(&mut response)
        .map_err(|error| PrayError::Network(error.to_string()))?;
    let (status, response_body) = split_http_response(&response)?;
    if !(200..300).contains(&status) {
        return Err(PrayError::Network(format!(
            "request to {url} failed with status {status}: {response_body}"
        )));
    }
    serde_json::from_str(response_body).map_err(|error| PrayError::Parse {
        kind: "auth response",
        message: error.to_string(),
    })
}

fn split_http_url(url: &str) -> PrayResult<((String, u16), String)> {
    let url = url
        .strip_prefix("http://")
        .ok_or_else(|| PrayError::Unsupported("only http:// URLs are supported".to_string()))?;
    let (host_port, path) = url.split_once('/').unwrap_or((url, ""));
    let (host, port) = host_port
        .split_once(':')
        .ok_or_else(|| PrayError::Unsupported("URL must include a port".to_string()))?;
    let port = port
        .parse::<u16>()
        .map_err(|error| PrayError::Unsupported(error.to_string()))?;
    Ok(((host.to_string(), port), format!("/{}", path)))
}

fn split_http_response(response: &str) -> PrayResult<(u16, &str)> {
    let (header, body) = response
        .split_once("\r\n\r\n")
        .ok_or_else(|| PrayError::Resolution("invalid HTTP response".to_string()))?;
    let status = header
        .lines()
        .next()
        .and_then(|line| line.split_whitespace().nth(1))
        .and_then(|status| status.parse::<u16>().ok())
        .ok_or_else(|| PrayError::Resolution("missing HTTP status".to_string()))?;
    Ok((status, body))
}

fn trim_trailing_slash(value: &str) -> String {
    value.trim_end_matches('/').to_string()
}
