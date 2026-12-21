use pray_core::analysis::analyze;
use std::path::Path;

#[test]
fn windows_respect_filtered_documents() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../testdata/shared/analysis");
    let report = analyze(
        &root,
        &root,
        &root,
        Some("sample.prayspec"),
        Some("options.json"),
    )
    .unwrap();
    let docs = &report["reports"][0]["documents"];
    assert_eq!(docs.as_array().unwrap().len(), 3);
    assert_eq!(docs[0]["diversity"]["mattr"], 0.0);
    assert_eq!(docs[1]["diversity"]["mattr"], 0.777778);
    assert_eq!(docs[2]["tokens"], 4);
    assert_eq!(
        docs[2]["words"]["top"],
        serde_json::json!([["25", 2], ["اَب", 2]])
    );
}

#[test]
fn frequency_offsets_include_skipped_numbers_and_combining_marks() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../testdata/shared/analysis");
    let rows = analyze(
        &root,
        &root,
        &root,
        Some("sample.prayspec"),
        Some("frequency.json"),
    )
    .unwrap();
    let row = rows
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["normalized"] == "اَب" && row["unit"] == "words")
        .unwrap();
    assert_eq!(
        row["locations"],
        serde_json::json!([[0, 1, 1, 0], [0, 1, 8, 0]])
    );
    assert_eq!(row["originals"], serde_json::json!([["اَب", 2]]));
}
