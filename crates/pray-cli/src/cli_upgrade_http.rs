use pray_core::cli_upgrade::{require_https_url, same_https_origin};
use pray_core::{PrayError, PrayResult};

pub(crate) fn http_get_text(url: &str, expected_origin: Option<&str>) -> PrayResult<String> {
    let bytes = http_get_bytes(url, expected_origin)?;
    String::from_utf8(bytes).map_err(|error| {
        PrayError::Unsupported(format!("response for {url} was not utf-8: {error}"))
    })
}

pub(crate) fn http_get_bytes(url: &str, expected_origin: Option<&str>) -> PrayResult<Vec<u8>> {
    require_https_url(url)?;
    if expected_origin.is_none() && !github_download_host_allowed(url) {
        return Err(PrayError::Integrity("untrusted release host".into()));
    }
    let expected_origin = expected_origin.map(str::to_string);
    let redirect_origin = expected_origin.clone();
    let client = reqwest::Client::builder()
        .user_agent(concat!(
            env!("CARGO_PKG_NAME"),
            "/",
            env!("CARGO_PKG_VERSION")
        ))
        .redirect(reqwest::redirect::Policy::custom(move |attempt| {
            if attempt.previous().len() >= 10 {
                return attempt.error("release redirect limit exceeded");
            }
            let next_text = attempt.url().to_string();
            if !next_text.starts_with("https://") {
                return attempt.error(format!("refusing non-https redirect to {next_text}"));
            }
            if let Some(origin) = redirect_origin.as_deref() {
                if same_https_origin(origin, &next_text) {
                    return attempt.follow();
                }
                return attempt.error(format!("refusing cross-origin redirect to {next_text}"));
            }
            if github_download_host_allowed(&next_text) {
                return attempt.follow();
            }
            attempt.error(format!("refusing redirect to untrusted host {next_text}"))
        }))
        .build()
        .map_err(|error| PrayError::Unsupported(format!("HTTP client setup failed: {error}")))?;
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|error| PrayError::Unsupported(format!("HTTP runtime setup failed: {error}")))?;
    runtime.block_on(async {
        let mut response = client.get(url).send().await.map_err(|error| {
            PrayError::Unsupported(format!("HTTP request failed for {url}: {error}"))
        })?;
        let final_url = response.url().clone();
        require_https_url(final_url.as_str())?;
        if let Some(origin) = expected_origin.as_deref() {
            if !same_https_origin(origin, final_url.as_str()) {
                return Err(PrayError::Integrity(format!(
                    "download left release origin: {final_url}"
                )));
            }
        } else if !github_download_host_allowed(final_url.as_str()) {
            return Err(PrayError::Integrity(format!(
                "download left github asset hosts: {final_url}"
            )));
        }
        let status = response.status();
        if !status.is_success() {
            return Err(PrayError::Unsupported(format!(
                "HTTP request for {url} returned {}",
                status.as_u16()
            )));
        }
        let mut body = Vec::new();
        while let Some(chunk) = response.chunk().await.map_err(|error| {
            PrayError::Unsupported(format!("HTTP response failed for {url}: {error}"))
        })? {
            if body.len() as u64 + chunk.len() as u64
                > pray_core::resource_limits::MAX_HTTP_RESPONSE_BYTES
            {
                return Err(PrayError::Integrity(
                    "release response exceeds size limit".into(),
                ));
            }
            body.extend_from_slice(&chunk);
        }
        Ok(body)
    })
}

pub(crate) fn github_download_host_allowed(url: &str) -> bool {
    let Some(host) = url
        .trim()
        .strip_prefix("https://")
        .and_then(|rest| rest.split('/').next())
        .map(|host| host.to_ascii_lowercase())
    else {
        return false;
    };
    matches!(
        host.as_str(),
        "github.com"
            | "api.github.com"
            | "objects.githubusercontent.com"
            | "release-assets.githubusercontent.com"
            | "githubusercontent.com"
    ) || host.ends_with(".githubusercontent.com")
}

#[cfg(test)]
mod tests {
    use super::github_download_host_allowed;

    #[test]
    fn github_hosts_allow_release_cdn() {
        assert!(github_download_host_allowed(
            "https://objects.githubusercontent.com/github-production-release-asset/1"
        ));
        assert!(!github_download_host_allowed("https://evil.example/asset"));
    }
}
