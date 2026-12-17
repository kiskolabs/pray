use crate::client_trust::env_truthy;
use std::env;

pub const DEFAULT_RELEASE_ORIGIN: &str = "https://pray.kisko.dev";
pub const DEFAULT_RELEASE_GITHUB: &str = "kiskolabs/pray";
pub const ENV_RELEASE_ORIGIN: &str = "PRAY_RELEASE_ORIGIN";
pub const ENV_RELEASE_GITHUB: &str = "PRAY_RELEASE_GITHUB";
pub const ENV_UPGRADE_SOURCE: &str = "PRAY_UPGRADE_SOURCE";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UpgradeMode {
    Auto,
    Binary,
    Source,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UpgradeConfig {
    pub release_origin: String,
    pub release_github: Option<String>,
    pub mode: UpgradeMode,
    pub offline: bool,
}

impl UpgradeConfig {
    pub fn from_env() -> Self {
        let release_origin = env::var(ENV_RELEASE_ORIGIN)
            .ok()
            .map(|value| value.trim().trim_end_matches('/').to_string())
            .filter(|value| !value.is_empty())
            .unwrap_or_else(|| DEFAULT_RELEASE_ORIGIN.to_string());
        let release_github = match env::var(ENV_RELEASE_GITHUB) {
            Ok(value) => {
                let trimmed = value.trim().to_string();
                if trimmed.is_empty() {
                    None
                } else {
                    Some(trimmed)
                }
            }
            Err(_) => Some(DEFAULT_RELEASE_GITHUB.to_string()),
        };
        let mode = parse_upgrade_mode(
            env::var(ENV_UPGRADE_SOURCE)
                .ok()
                .as_deref()
                .unwrap_or("auto"),
        );
        Self {
            release_origin,
            release_github,
            mode,
            offline: env_truthy("PRAY_OFFLINE"),
        }
    }

    pub fn uses_binary_sources(&self) -> bool {
        matches!(self.mode, UpgradeMode::Auto | UpgradeMode::Binary) && !self.offline
    }

    pub fn uses_source_fallback(&self) -> bool {
        matches!(self.mode, UpgradeMode::Auto | UpgradeMode::Source)
    }
}

fn parse_upgrade_mode(value: &str) -> UpgradeMode {
    match value.trim().to_ascii_lowercase().as_str() {
        "binary" => UpgradeMode::Binary,
        "source" => UpgradeMode::Source,
        _ => UpgradeMode::Auto,
    }
}

#[cfg(test)]
mod tests {
    use super::{
        parse_upgrade_mode, UpgradeConfig, UpgradeMode, DEFAULT_RELEASE_GITHUB,
        DEFAULT_RELEASE_ORIGIN, ENV_RELEASE_GITHUB, ENV_RELEASE_ORIGIN, ENV_UPGRADE_SOURCE,
    };
    use std::sync::{Mutex, OnceLock};

    fn env_lock() -> &'static Mutex<()> {
        static LOCK: OnceLock<Mutex<()>> = OnceLock::new();
        LOCK.get_or_init(|| Mutex::new(()))
    }

    #[test]
    fn parses_upgrade_mode_values() {
        assert_eq!(parse_upgrade_mode("auto"), UpgradeMode::Auto);
        assert_eq!(parse_upgrade_mode("BINARY"), UpgradeMode::Binary);
        assert_eq!(parse_upgrade_mode("source"), UpgradeMode::Source);
        assert_eq!(parse_upgrade_mode("other"), UpgradeMode::Auto);
    }

    #[test]
    fn from_env_honors_origin_github_and_source_overrides() {
        let _guard = env_lock().lock().expect("lock");
        std::env::set_var(ENV_RELEASE_ORIGIN, "https://mirror.example");
        std::env::set_var(ENV_RELEASE_GITHUB, "");
        std::env::set_var(ENV_UPGRADE_SOURCE, "binary");
        std::env::remove_var("PRAY_OFFLINE");
        let config = UpgradeConfig::from_env();
        std::env::remove_var(ENV_RELEASE_ORIGIN);
        std::env::remove_var(ENV_RELEASE_GITHUB);
        std::env::remove_var(ENV_UPGRADE_SOURCE);
        assert_eq!(config.release_origin, "https://mirror.example");
        assert_eq!(config.release_github, None);
        assert_eq!(config.mode, UpgradeMode::Binary);
        assert!(config.uses_binary_sources());
        assert!(!config.uses_source_fallback());
    }

    #[test]
    fn from_env_defaults_match_public_constants() {
        let _guard = env_lock().lock().expect("lock");
        std::env::remove_var(ENV_RELEASE_ORIGIN);
        std::env::remove_var(ENV_RELEASE_GITHUB);
        std::env::remove_var(ENV_UPGRADE_SOURCE);
        std::env::remove_var("PRAY_OFFLINE");
        let config = UpgradeConfig::from_env();
        assert_eq!(config.release_origin, DEFAULT_RELEASE_ORIGIN);
        assert_eq!(
            config.release_github.as_deref(),
            Some(DEFAULT_RELEASE_GITHUB)
        );
        assert_eq!(config.mode, UpgradeMode::Auto);
    }
}
