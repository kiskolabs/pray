fn main() {
    println!("cargo::rerun-if-changed=Cargo.toml");
    println!("cargo::rerun-if-env-changed=DEVELOPER_DIR");
    println!("cargo::rerun-if-env-changed=SDKROOT");
    // Delayed framework initialization can crash on first TLS use on x86_64 under Rosetta.
    if cfg!(target_os = "macos")
        && std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos")
        && std::env::var("CARGO_CFG_TARGET_ARCH").as_deref() == Ok("aarch64")
        && std::env::var("PROFILE").as_deref() == Ok("release")
        && std::env::var_os("RUSTC_LINKER").is_none()
    {
        delay_platform_trust();
    }
}

fn delay_platform_trust() {
    // Keep platform trust on the first TLS call without initializing it for local commands.
    let flags = "-Wl,-delay_framework,CoreFoundation,-delay_framework,Security";
    let supported = std::process::Command::new("xcrun")
        .args([
            "--sdk",
            "macosx",
            "cc",
            "-arch",
            "arm64",
            "-dynamiclib",
            "-x",
            "c",
            "/dev/null",
            flags,
            "-o",
            "/dev/null",
        ])
        .output()
        .is_ok_and(|result| result.status.success());
    if supported {
        println!("cargo::rustc-link-arg={flags}");
    }
}
