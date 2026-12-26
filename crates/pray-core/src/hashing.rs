use sha2::{Digest, Sha256};

pub const LOCAL_EMBED_PACKAGE: &str = "local";

pub fn sha256_hex(bytes: &[u8]) -> String {
    hex_digest("", &Sha256::digest(bytes))
}

pub fn sha256_prefixed(bytes: &[u8]) -> String {
    prefixed_hex_digest(Sha256::digest(bytes))
}

pub(crate) fn sha256_stream(write: impl FnOnce(&mut Sha256)) -> String {
    let mut hasher = Sha256::new();
    write(&mut hasher);
    prefixed_hex_digest(hasher.finalize())
}

pub(crate) fn prefixed_hex_digest(digest: impl AsRef<[u8]>) -> String {
    hex_digest("sha256:", digest.as_ref())
}

fn hex_digest(prefix: &str, digest: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(prefix.len() + digest.len() * 2);
    output.push_str(prefix);
    for byte in digest {
        output.push(HEX[(byte >> 4) as usize] as char);
        output.push(HEX[(byte & 0xf) as usize] as char);
    }
    output
}

pub fn marker_id(seed: &str) -> String {
    sha256_hex(seed.as_bytes())[0..8].to_string()
}

pub fn normalize_line_endings(text: &str) -> String {
    if !text.contains('\r') {
        return text.to_string();
    }
    text.replace("\r\n", "\n").replace('\r', "\n")
}

pub fn checksum_managed_span_content(body: &str) -> String {
    sha256_prefixed(
        normalize_line_endings(body)
            .trim_end_matches('\n')
            .as_bytes(),
    )
}

pub fn checksum_managed_body_line_refs(body_lines: &[&str]) -> String {
    let body_lines = trim_trailing_empty_lines(body_lines);
    let mut hasher = Sha256::new();
    for (index, line) in body_lines.iter().enumerate() {
        if index > 0 {
            hasher.update(b"\n");
        }
        let line = if index + 1 == body_lines.len() {
            line.trim_end_matches(['\r', '\n'])
        } else {
            line
        };
        update_line_endings_normalized(&mut hasher, line);
    }
    prefixed_hex_digest(hasher.finalize())
}

fn trim_trailing_empty_lines<'a>(mut lines: &'a [&'a str]) -> &'a [&'a str] {
    while lines
        .last()
        .is_some_and(|line| line.trim_end_matches(['\r', '\n']).is_empty())
    {
        lines = &lines[..lines.len() - 1];
    }
    lines
}

fn update_line_endings_normalized(hasher: &mut Sha256, line: &str) {
    if !line.contains('\r') {
        hasher.update(line.as_bytes());
        return;
    }
    hasher.update(normalize_line_endings(line).as_bytes());
}

#[cfg(test)]
mod tests {
    use super::{checksum_managed_body_line_refs, checksum_managed_span_content};

    #[test]
    fn checksum_trims_trailing_newlines() {
        let checksum = checksum_managed_span_content("alpha\nbeta\n\n");
        assert_eq!(checksum, checksum_managed_span_content("alpha\nbeta"));
    }

    #[test]
    fn checksum_body_line_refs_matches_joined_content() {
        let joined = checksum_managed_span_content("alpha\nbeta\n\n");
        let refs = checksum_managed_body_line_refs(&["alpha", "beta", "", ""]);
        assert_eq!(joined, refs);

        let blank_line = checksum_managed_span_content("alpha\n\nbeta");
        assert_eq!(
            blank_line,
            checksum_managed_body_line_refs(&["alpha", "", "beta"])
        );
    }
}
