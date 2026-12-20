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

pub fn verify_staged_release(
    staged: &std::path::Path,
    platform: &str,
    version: &str,
    commit: Option<&str>,
) -> crate::PrayResult<()> {
    use std::fs;
    use std::io::{Read, Seek, SeekFrom};
    let invalid = || crate::PrayError::Integrity("staged release identity mismatch".into());
    let root = staged.parent().ok_or_else(invalid)?;
    let source = fs::read_to_string(root.join("SOURCE_COMMIT"))?;
    let source = source.trim();
    if fs::read_to_string(root.join("VERSION"))?.trim() != version
        || !matches!(source.len(), 40 | 64)
        || !source.bytes().all(|c| c.is_ascii_hexdigit())
        || commit.is_some_and(|expected| expected != source)
    {
        return Err(invalid());
    }
    let mut file = fs::File::open(staged)?;
    let mut header = [0; 64];
    file.read_exact(&mut header)?;
    let valid = match platform {
        "x86_64-unknown-linux-gnu" => {
            header.starts_with(b"\x7fELF\x02\x01") && header[18..20] == [62, 0]
        }
        "x86_64-pc-windows-msvc" if header.starts_with(b"MZ") => {
            let offset = u32::from_le_bytes(header[60..64].try_into().unwrap());
            file.seek(SeekFrom::Start(offset.into()))?;
            file.read_exact(&mut header[..6])?;
            &header[..6] == b"PE\0\0\x64\x86"
        }
        "universal-apple-darwin" if header.starts_with(b"\xca\xfe\xba\xbe\0\0\0\x02") => {
            let cpus = [&header[8..12], &header[28..32]];
            cpus.contains(&b"\x01\0\0\x07".as_slice()) && cpus.contains(&b"\x01\0\0\x0c".as_slice())
        }
        _ => false,
    };
    if !valid {
        return Err(invalid());
    }
    Ok(())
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
