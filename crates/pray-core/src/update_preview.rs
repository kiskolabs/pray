use crate::hashing::sha256_hex;
use serde::{Deserialize, Serialize};

// RFC 0125 requires byte-sorted keys. Serde emits struct fields in declaration order.
#[derive(Serialize, Deserialize)]
pub struct UpdatePlan {
    pub lock_before: Option<String>,
    pub manifest_after: String,
    pub manifest_before: String,
    pub packages: Vec<Package>,
    pub version: u8,
}

#[derive(Serialize, Deserialize)]
pub struct Package {
    pub from: Option<Pin>,
    pub name: String,
    pub paths: Vec<PathAction>,
    pub source: Option<String>,
    pub spec_after: Option<String>,
    pub spec_before: Option<String>,
    pub to: Option<Pin>,
}

#[derive(Serialize, Deserialize)]
pub struct Pin {
    pub artifact: Option<String>,
    pub commit: Option<String>,
    pub constraint: Option<String>,
    pub tree: Option<String>,
    pub version: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PathAction {
    pub action: String,
    pub after: Option<String>,
    pub base: Option<String>,
    pub before: Option<String>,
    pub path: String,
    pub upstream: Option<String>,
}

impl UpdatePlan {
    pub fn canonical_json(&mut self) -> String {
        self.packages
            .sort_by(|a, b| (&a.name, &a.source).cmp(&(&b.name, &b.source)));
        for package in &mut self.packages {
            package.paths.sort_by(|a, b| a.path.cmp(&b.path));
        }
        serde_json::to_string(self).expect("plan contains only JSON primitives")
    }

    pub fn id(&mut self) -> String {
        sha256_hex(self.canonical_json().as_bytes())[..24].to_owned()
    }
}
