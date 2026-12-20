use pray_core::{
    constraint::version_satisfies, manifest::parse_manifest, package_spec::parse_package_spec,
};
use proptest::prelude::*;

proptest! {
    #[test]
    fn pessimistic_ranges_follow_release_intervals(
        major in 0u16..20, minor in 0u16..20, patch in 0u16..20,
        delta in 0u16..3, next_minor in 0u16..20, next_patch in 0u16..20,
    ) {
        let version = format!("{}.{}.{}", major + delta, next_minor, next_patch);
        let wide = format!("~> {major}.{minor}");
        let narrow = format!("~> {major}.{minor}.{patch}");
        let same_major = delta == 0;
        prop_assert_eq!(version_satisfies(&version, &wide).unwrap(), same_major && next_minor >= minor);
        let expected = same_major && next_minor == minor && next_patch >= patch;
        prop_assert_eq!(version_satisfies(&version, &narrow).unwrap(), expected);
        let combined = format!("{wide},{narrow}");
        prop_assert_eq!(version_satisfies(&version, &combined).unwrap(), expected);
    }

    #[test]
    fn trivia_preserves_model_and_literal_data(name in "[a-z]{1,14}", spaces in 1usize..8) {
        let indent = " ".repeat(spaces);
        let entry = format!("pray \"sample/{name}\", path: \"packages/{name}\"");
        let manifest = |line: &str| parse_manifest(&format!("prayfile \"1\"\ncompose \"A.md\" do\n{line}\nend\n")).unwrap();
        let decorated = format!("{indent}{entry} # ignored");
        prop_assert_eq!(manifest(&entry).manifest_hash().unwrap(), manifest(&decorated).manifest_hash().unwrap());
        let spec = |line: &str| parse_package_spec(&format!(
            "Package::Specification.new do |spec|\nspec.name = \"sample/{name}\"\nspec.files = [\"note.md\"]\n{line}\nend\n"
        )).unwrap();
        let assignment = format!("spec.summary = \"{name} # text\"");
        let actual = spec(&format!("{indent}{assignment} # ignored"));
        prop_assert_eq!(&actual, &spec(&assignment));
        prop_assert_eq!(actual.summary, Some(format!("{name} # text")));
    }
}

#[test]
fn pessimistic_upper_bound_need_not_fit_in_a_version_component() {
    let max = u64::MAX;
    for (version, range) in [
        (format!("{max}.2.0"), format!("~> {max}.1")),
        (format!("1.{max}.3"), format!("~> 1.{max}.2")),
    ] {
        assert!(version_satisfies(&version, &range).unwrap());
    }
}

#[test]
fn three_package_cycles_match_positive_length_reachability() {
    use pray_core::dependency_graph::find_dependency_cycle;
    use std::collections::BTreeMap;

    for mask in 0..(1 << 9) {
        let mut edges = BTreeMap::<String, Vec<String>>::new();
        let mut reach = [[false; 3]; 3];
        for (from, row) in reach.iter_mut().enumerate() {
            let targets = edges.entry(from.to_string()).or_default();
            for (to, connected) in row.iter_mut().enumerate() {
                if mask & (1 << (3 * from + to)) != 0 {
                    *connected = true;
                    targets.push(to.to_string());
                }
            }
        }
        for via in 0..3 {
            for from in 0..3 {
                for to in 0..3 {
                    reach[from][to] |= reach[from][via] && reach[via][to];
                }
            }
        }
        let cycle = find_dependency_cycle(&edges);
        assert_eq!(cycle.is_some(), (0..3).any(|i| reach[i][i]), "{edges:?}");
        if let Some(path) = cycle {
            assert!(path.len() >= 2);
            assert_eq!(path.first(), path.last());
            for pair in path.windows(2) {
                assert!(edges[&pair[0]].contains(&pair[1]));
            }
        }
    }
}
