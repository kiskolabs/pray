#[cfg(not(unix))]
#[test]
fn ssh_agent_unsupported_before_read_or_challenge() {
    let status = std::process::Command::new(env!("CARGO_BIN_EXE_pray"))
        .args([
            "login",
            "--server",
            "https://unused.invalid",
            "--email",
            "test@unused.invalid",
            "--ssh-agent",
            "--public-key",
            "missing.pub",
        ])
        .status()
        .unwrap();
    assert_eq!(status.code(), Some(8));
}
