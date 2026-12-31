use super::*;

#[test]
fn expands_semicolon_one_liner() {
    let parts = expand_statement_surface(
        r#"pray do; support_email("a@pray-fixture.7c3e9a1b"); security_email("b@pray-fixture.7c3e9a1b"); end"#,
    );
    assert_eq!(
        parts,
        vec![
            "pray do".to_string(),
            r#"support_email "a@pray-fixture.7c3e9a1b""#.to_string(),
            r#"security_email "b@pray-fixture.7c3e9a1b""#.to_string(),
            "end".to_string(),
        ]
    );
}

#[test]
fn expands_brace_block() {
    let parts = expand_statement_surface(
        r#"pray{support_email("a@pray-fixture.7c3e9a1b");security_email("b@pray-fixture.7c3e9a1b")}"#,
    );
    assert_eq!(
        parts,
        vec![
            "pray do".to_string(),
            r#"support_email "a@pray-fixture.7c3e9a1b""#.to_string(),
            r#"security_email "b@pray-fixture.7c3e9a1b""#.to_string(),
            "end".to_string(),
        ]
    );
}

#[test]
fn unwraps_compose_call_parens() {
    assert_eq!(
        expand_statement_surface(r#"compose("a)b.md") do"#),
        [r#"compose "a)b.md" do"#]
    );
    let parts = expand_statement_surface(r#"compose("AGENTS.md") do"#);
    assert_eq!(parts, vec![r#"compose "AGENTS.md" do"#.to_string()]);
}

#[test]
fn expands_compose_brace_block() {
    let parts = expand_statement_surface(r#"compose("AGENTS.md"){ pray "sample/base", "~> 1.0" }"#);
    assert_eq!(
        parts,
        vec![
            r#"compose "AGENTS.md" do"#.to_string(),
            r#"pray "sample/base", "~> 1.0""#.to_string(),
            "end".to_string(),
        ]
    );
}

#[test]
fn splits_symbol_call_form() {
    let (key, value) = split_symbol_assignment(r#"support_email("contact@pray-fixture.7c3e9a1b")"#)
        .expect("split");
    assert_eq!(key, "support_email");
    assert_eq!(value, r#""contact@pray-fixture.7c3e9a1b""#);
}

#[test]
fn leaves_assignment_map_literals_alone() {
    let statement = r#"spec.exports = { "AGENTS.md" => "templates/agents.md" }"#;
    assert_eq!(
        expand_statement_surface(statement),
        vec![statement.to_string()]
    );
}
