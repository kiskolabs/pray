use super::*;
use crate::{
    format_manifest::format_recommended, manifest::parse_manifest, package_spec::parse_package_spec,
};
use proptest::prelude::*;
use proptest::test_runner::RngSeed;

const SPEC: &str = include_str!("../../../fixtures/render/inputs/packages/base/base.prayspec");
const MANIFEST: &str = include_str!("../../../fixtures/render/inputs/Prayfile");

proptest! {
    #![proptest_config(ProptestConfig { cases: 48, rng_seed: RngSeed::Fixed(127), ..ProptestConfig::default() })]
    #[test]
    fn input_contract(seed in any::<i32>(), name in "[a-z]{0,15}", flag in any::<bool>()){
        let spec=parse_package_spec(&SPEC.replace("\"name\" => {}","\"name\" => {default: \"default\"}")).unwrap();
        let parsed=parse_manifest(&MANIFEST.replace("-7",&seed.to_string()).replace("false",&flag.to_string()).replace("winner",&name)).unwrap();
        let formatted=format_recommended(&parsed,&BTreeMap::new()).unwrap();
        let mut m=parse_manifest(&formatted).unwrap();
        let render=|m:&Manifest,text:&str|substitute(text,m,Some(&spec),"note",Path::new("OUT.md"));
        for expected in [name.as_str(),"prayer","project","default"]{
            prop_assert_eq!(render(&m,"((pray:name))").unwrap(),expected);
            if !m.export_binds.is_empty(){m.export_binds.clear();}
            else if !m.prayer_binds.is_empty(){m.prayer_binds.clear();}
            else {m.symbols.remove("name");}
        }
        let text=render(&m,"((pray:count)) ((pray:enabled)) ((pray:level)) ((pray:items))").unwrap();
        prop_assert_eq!(&text,&format!("{seed} {flag} low [1,2]"));
        prop_assert_eq!(render(&m,&text).unwrap(),text);
        prop_assert_eq!(render(&m,"((literal:pray:name))").unwrap(),"((pray:name))");
        m.symbols.insert("count".into(),seed.to_string().into());
        for policy in ["legacy","declared","strict"]{
            m.symbols_policy=Some(policy.to_owned());
            prop_assert!(render(&m,"((pray:count))").is_err());
        }
        let unknown=SPEC.replace("\"Int\"",&format!("\"Unknown{name}\""));
        prop_assert!(parse_package_spec(&unknown).is_err());
        let bad_default=SPEC.replace("default: \"OK\"",&format!("default: {seed}"));
        prop_assert!(parse_package_spec(&bad_default).is_err());
        m.symbols_policy=None;
        m.symbols.insert("name".into(),name.clone().into());
        let legacy=substitute("x((pray:name))",&m,None,"local",Path::new("out")).unwrap();
        prop_assert_eq!(legacy,format!("x{name}"));
    }
}
