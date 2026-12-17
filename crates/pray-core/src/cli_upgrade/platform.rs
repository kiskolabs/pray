use super::archive::ArchiveKind;

pub fn host_release_platform() -> Option<&'static str> {
    match (std::env::consts::OS, std::env::consts::ARCH) {
        ("macos", _) => Some("universal-apple-darwin"),
        ("linux", "x86_64") => Some("x86_64-unknown-linux-gnu"),
        ("windows", "x86_64") => Some("x86_64-pc-windows-msvc"),
        _ => None,
    }
}

pub fn host_executable_name() -> &'static str {
    if cfg!(windows) {
        "pray.exe"
    } else {
        "pray"
    }
}

pub fn release_archive_kind(platform: &str) -> ArchiveKind {
    if platform.contains("windows") {
        ArchiveKind::Zip
    } else {
        ArchiveKind::TarGz
    }
}

pub fn archive_extension(kind: ArchiveKind) -> &'static str {
    match kind {
        ArchiveKind::TarGz => "tar.gz",
        ArchiveKind::Zip => "zip",
    }
}

#[cfg(test)]
mod tests {
    use super::{archive_extension, release_archive_kind};
    use crate::cli_upgrade::ArchiveKind;

    #[test]
    fn windows_platform_uses_zip() {
        assert_eq!(
            release_archive_kind("x86_64-pc-windows-msvc"),
            ArchiveKind::Zip
        );
        assert_eq!(archive_extension(ArchiveKind::Zip), "zip");
    }

    #[test]
    fn unix_platforms_use_tar_gz() {
        assert_eq!(
            release_archive_kind("universal-apple-darwin"),
            ArchiveKind::TarGz
        );
        assert_eq!(
            release_archive_kind("x86_64-unknown-linux-gnu"),
            ArchiveKind::TarGz
        );
    }
}
