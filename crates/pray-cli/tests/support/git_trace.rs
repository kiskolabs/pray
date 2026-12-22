use std::fs::{self, File};
use std::path::Path;
use std::process::{Command, Output};

// Git and the CLI append to one stream so a late progress report cannot pass.
pub fn run(root: &Path, command: Command) -> Vec<String> {
    let (result, events) = capture(root, command);
    assert!(result.status.success(), "{events:?}");
    events
}

pub fn capture(root: &Path, mut command: Command) -> (Output, Vec<String>) {
    let path = root.join("events");
    File::create(&path).unwrap();
    let log = File::options().append(true).open(&path).unwrap();
    let result = command
        .stderr(log)
        .env("GIT_TRACE2_EVENT", &path)
        .output()
        .unwrap();
    let text = fs::read_to_string(path).unwrap();
    let events: Vec<String> = text
        .lines()
        .filter_map(|line| {
            let Ok(event) = serde_json::from_str::<serde_json::Value>(line) else {
                return Some(line.to_owned());
            };
            if event["event"] != "start" {
                return None;
            }
            let args = event["argv"].as_array()?;
            args.iter().find_map(|value| match value.as_str()? {
                "clone" | "fetch" => Some(value.as_str()?.to_owned()),
                _ => None,
            })
        })
        .collect();
    (result, events)
}
