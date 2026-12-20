use super::*;
use pray_core::auth::{
    AuthSshKeyChallengeRequest, AuthSshKeyChallengeResponse, AuthSshKeyLoginRequest,
    AuthSshKeyLoginResponse,
};

pub fn login_with_ssh_agent(
    server_url: &str,
    public_key_path: &Path,
    session_root: &Path,
) -> PrayResult<SessionFile> {
    let public_key = fs::read_to_string(public_key_path)?;
    let challenge: AuthSshKeyChallengeResponse = post_json(
        &format!(
            "{}/v1/auth/ssh-keys/challenge",
            trim_trailing_slash(server_url)
        ),
        &AuthSshKeyChallengeRequest {
            public_key: public_key.trim().to_string(),
        },
    )?;
    let signature = ssh_agent_sign(public_key.trim(), challenge.challenge.as_bytes())?;
    let response: AuthSshKeyLoginResponse = post_json(
        &format!("{}/v1/auth/ssh-keys/login", trim_trailing_slash(server_url)),
        &AuthSshKeyLoginRequest {
            public_key: public_key.trim().to_string(),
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
            kind: "ssh_key".to_string(),
            signer_fingerprint: Some(challenge.fingerprint),
        },
    )
}

fn ssh_agent_sign(public_key: &str, message: &[u8]) -> PrayResult<String> {
    let agent_socket = std::env::var("SSH_AUTH_SOCK")
        .map_err(|_| PrayError::Unsupported("SSH_AUTH_SOCK is not set".to_string()))?;
    let mut stream = std::os::unix::net::UnixStream::connect(agent_socket)?;
    let raw_key_bytes =
        pray_core::package_integrity::verifying_key_bytes_from_ssh_public_key(public_key)?;
    let mut public_key_blob = Vec::new();
    write_ssh_string(&mut public_key_blob, b"ssh-ed25519")?;
    write_ssh_string(&mut public_key_blob, &raw_key_bytes)?;
    let mut payload = Vec::new();
    write_ssh_string(&mut payload, &public_key_blob)?;
    write_ssh_string(&mut payload, message)?;
    payload.extend_from_slice(&0u32.to_be_bytes());
    write_ssh_message(&mut stream, 13, &payload)?;
    let (message_type, response) = read_ssh_message(&mut stream)?;
    if message_type != 14 {
        return Err(PrayError::Resolution(format!(
            "ssh agent returned unexpected message type: {message_type}"
        )));
    }
    let signature_blob = read_ssh_string_bytes(&response)?;
    parse_ssh_signature_blob(signature_blob)
}

fn parse_ssh_signature_blob(mut signature_blob: &[u8]) -> PrayResult<String> {
    let algorithm = read_ssh_string(&mut signature_blob)?;
    if algorithm != b"ssh-ed25519" {
        return Err(PrayError::Unsupported(format!(
            "unsupported ssh signature algorithm: {}",
            String::from_utf8_lossy(algorithm)
        )));
    }
    let signature = read_ssh_string(&mut signature_blob)?;
    Ok(STANDARD.encode(signature))
}

fn write_ssh_message(
    stream: &mut std::os::unix::net::UnixStream,
    message_type: u8,
    payload: &[u8],
) -> PrayResult<()> {
    let mut buffer = Vec::new();
    buffer.push(message_type);
    buffer.extend_from_slice(payload);
    pray_core::ssh_rpc::write_frame(stream, &buffer)
}

fn read_ssh_message(stream: &mut std::os::unix::net::UnixStream) -> PrayResult<(u8, Vec<u8>)> {
    let buffer = pray_core::ssh_rpc::read_frame(stream)?;
    let (&message_type, payload) = buffer
        .split_first()
        .ok_or_else(|| PrayError::Resolution("empty ssh agent response".to_string()))?;
    Ok((message_type, payload.to_vec()))
}

fn write_ssh_string(buffer: &mut Vec<u8>, bytes: &[u8]) -> PrayResult<()> {
    let length = u32::try_from(bytes.len())
        .map_err(|_| PrayError::Unsupported("SSH field too large".to_string()))?;
    buffer.extend_from_slice(&length.to_be_bytes());
    buffer.extend_from_slice(bytes);
    Ok(())
}

fn read_ssh_string<'a>(cursor: &mut &'a [u8]) -> PrayResult<&'a [u8]> {
    let (length, rest) = cursor
        .split_first_chunk::<4>()
        .ok_or_else(|| PrayError::Resolution("truncated ssh field".to_string()))?;
    let (value, rest) = usize::try_from(u32::from_be_bytes(*length))
        .ok()
        .and_then(|length| rest.split_at_checked(length))
        .ok_or_else(|| PrayError::Resolution("truncated ssh agent response".to_string()))?;
    *cursor = rest;
    Ok(value)
}

fn read_ssh_string_bytes(mut buffer: &[u8]) -> PrayResult<&[u8]> {
    read_ssh_string(&mut buffer)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::net::UnixStream;

    #[test]
    fn rejects_oversized_agent_reply_before_reading_payload() {
        let (mut client, mut agent) = UnixStream::pair().unwrap();
        let size = u32::try_from(pray_core::ssh_rpc::MAX_FRAME_BYTES + 1).unwrap();
        agent.write_all(&size.to_be_bytes()).unwrap();
        drop(agent);
        assert!(matches!(
            read_ssh_message(&mut client),
            Err(PrayError::Unsupported(_))
        ));
    }

    #[test]
    fn agent_message_round_trip_and_truncated_string() {
        let (mut client, mut agent) = UnixStream::pair().unwrap();
        write_ssh_message(&mut client, 13, b"payload").unwrap();
        assert_eq!(
            read_ssh_message(&mut agent).unwrap(),
            (13, b"payload".to_vec())
        );
        for value in [&[0, 0, 0][..], &[0, 0, 0, 2, 1], &[255; 4]] {
            assert!(read_ssh_string_bytes(value).is_err());
        }
    }
}
