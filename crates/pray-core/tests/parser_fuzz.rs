use pray_core::manifest::parse_manifest;
use pray_core::package_spec::parse_package_spec;
use proptest::prelude::*;

proptest! {
    #[test]
    fn parse_manifest_does_not_panic(input in "\\PC*") {
        let _ = parse_manifest(&input);
    }

    #[test]
    fn parse_package_spec_does_not_panic(input in "\\PC*") {
        let _ = parse_package_spec(&input);
    }

    #[test]
    fn parse_manifest_lossy_bytes_do_not_panic(bytes in prop::collection::vec(any::<u8>(), 0..512)) {
        let input = String::from_utf8_lossy(&bytes);
        let _ = parse_manifest(&input);
    }

    #[test]
    fn parse_package_spec_lossy_bytes_do_not_panic(
        bytes in prop::collection::vec(any::<u8>(), 0..512)
    ) {
        let input = String::from_utf8_lossy(&bytes);
        let _ = parse_package_spec(&input);
    }
}

#[test]
fn known_valid_manifest_still_parses_under_fuzz_suite() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
target :tool_a do
  output "INSTRUCTIONS.md"
end
pray "sample/base", "~> 1.0"
"#,
    )
    .expect("valid manifest");
    assert_eq!(manifest.packages[0].name, "sample/base");
}

#[test]
fn known_valid_package_spec_still_parses_under_fuzz_suite() {
    let package = parse_package_spec(
        r#"
Package::Specification.new do |spec|
  spec.name = "sample/base"
  spec.version = "1.0.0"
  spec.files = ["README.md"]
end
"#,
    )
    .expect("valid package spec");
    assert_eq!(package.name, "sample/base");
}

#[test]
fn mixed_surface_preserves_escaped_and_quoted_package_arguments_at_scale() {
    let mut input = String::from(
        "prayfile \"1\"\ntemplate    do\n  title \"Fråga\"\nend\ncompose \"A.md\" do\n",
    );
    for index in 0..100 {
        input.push_str(&format!("  pray \"demo/{index}\", path: \"a/å;#{{x}},:=>(b){index}\",\n    exports: [\"a\\\"b\", 'c'] # note\n"));
    }
    input.push_str("end\n");
    let manifest = parse_manifest(&input).unwrap();
    assert_eq!(manifest.packages.len(), 100);
    assert_eq!(manifest.symbols["title"], "Fråga");
    for (index, package) in manifest.packages.iter().enumerate() {
        assert_eq!(
            package.path.as_ref().unwrap(),
            &format!("a/å;#{{x}},:=>(b){index}")
        );
        assert_eq!(package.exports, ["a\"b", "c"]);
    }
}

proptest! {
    #[test]
    fn quoted_values_and_map_keys_round_trip(value in "[^\\p{Cc}]*") {
        use pray_core::literal::{parse_literal, parse_literal_map, LiteralValue};
        for quote in ['\'', '"'] {
            let escaped = value.replace('\\', "\\\\").replace(quote,&format!("\\{quote}"));
            let literal = format!("{quote}{escaped}{quote}");
            let parsed = parse_literal(&literal).unwrap();
            prop_assert_eq!(&parsed, &LiteralValue::String(value.clone()));
            let map = parse_literal_map(&format!("{{{literal} => {literal}}}")).unwrap();
            prop_assert_eq!(map.get(&value),Some(&parsed));
            prop_assert!(parse_literal(&literal[..literal.len()-1]).is_err());
        }
    }
}
