use super::{git_trace, UpdateFixture};
use std::fs;

#[test]
fn latest_refreshes_once_per_command_even_when_constraints_change() {
    let fixture = UpdateFixture::new("~> 1.0");
    fixture.publish("2.0.0");
    for arguments in [
        &["update", "--latest", "--dry-run"][..],
        &["update", "sample/files", "--major"],
        &["update", "--latest"],
    ] {
        let events = git_trace::run(&fixture.root, fixture.command(arguments));
        assert_eq!(
            events.iter().filter(|line| *line == "fetch").count(),
            1,
            "{arguments:?}"
        );
    }
    let lock = pray_core::lockfile::read_lockfile(&fixture.consumer.join("Prayfile.lock")).unwrap();
    assert!(lock
        .package
        .iter()
        .any(|entry| entry.name == "sample/files" && entry.version == "2.0.0"));
}

#[test]
fn latest_uses_a_fresh_clone_without_fetching_again() {
    let fixture = UpdateFixture::new("~> 1.0");
    fs::remove_dir_all(fixture.root.join("cache")).unwrap();
    let events = git_trace::run(
        &fixture.root,
        fixture.command(&["-v", "update", "--latest"]),
    );
    let clone = events.iter().position(|event| event == "clone").unwrap();
    assert!(events[..clone].iter().any(|line| line.contains("Cloning")));
    assert_eq!(events.iter().filter(|line| *line == "clone").count(), 1);
    assert!(!events.iter().any(|line| line == "fetch"), "{events:?}");
}

#[test]
fn verbose_progress_precedes_the_fetch_and_respects_output_modes() {
    let fixture = UpdateFixture::new("~> 1.0");
    for args in [
        &["-v", "update", "--latest"][..],
        &["-v", "update", "--latest", "--dry-run"],
        &["-v", "plan", "--remote"],
        &["-v", "outdated", "--remote"],
    ] {
        let events = git_trace::run(&fixture.root, fixture.command(args));
        let fetch = events.iter().position(|line| line == "fetch").unwrap();
        let progress = &events[..fetch];
        assert!(
            progress.iter().any(|line| line.contains("Resolving")),
            "{events:?}"
        );
        assert!(
            progress.iter().any(|line| line.contains("Fetching")),
            "{events:?}"
        );
        assert!(!progress.iter().any(|line| line.contains("file://")));
    }
    for flag in ["--quiet", "--json"] {
        let result = fixture.success(&["-v", "update", "--latest", flag]);
        assert!(result.stderr.is_empty(), "{result:?}");
        if flag == "--json" {
            serde_json::from_slice::<serde_json::Value>(&result.stdout).unwrap();
        }
    }
}

#[test]
fn latest_without_new_constraints_refreshes_once() {
    let fixture = UpdateFixture::new("~> 1.0");
    let events = git_trace::run(&fixture.root, fixture.command(&["update", "--latest"]));
    assert_eq!(events.iter().filter(|line| *line == "fetch").count(), 1);
}

#[test]
fn unavailable_source_is_not_retried_for_each_package_or_reported_as_saved() {
    let fixture = UpdateFixture::new("~> 1.0");
    let path = fixture.consumer.join("Prayfile");
    let manifest = fs::read_to_string(&path).unwrap();
    let dist = fixture.root.join("distribution");
    let missing = fixture.root.join("missing");
    fs::rename(&dist, &missing).unwrap();
    let mut attempts = Vec::new();
    let mut declarations = manifest.clone();
    for index in 0..3 {
        fs::write(&path, &declarations).unwrap();
        let (output, events) =
            git_trace::capture(&fixture.root, fixture.command(&["-v", "update"]));
        assert_eq!(output.status.code(), Some(3));
        assert!(output.stdout.is_empty());
        attempts.push(events.iter().filter(|event| *event == "fetch").count());
        declarations.push_str(&format!("pray \"sample/more{index}\", source: \"dist\"\n"));
    }
    fs::rename(&missing, &dist).unwrap();
    fs::write(path, manifest).unwrap();
    fixture.success(&["update"]);
    assert!(attempts[0] > 0);
    assert_eq!(attempts, [attempts[0]; 3]);
}

#[test]
fn verbose_offline_install_reports_resolution_without_claiming_a_fetch() {
    let fixture = UpdateFixture::new("~> 1.0");
    let events = git_trace::run(
        &fixture.root,
        fixture.command(&["-v", "install", "--offline"]),
    );
    assert!(events.iter().any(|line| line.contains("Resolving")));
    assert!(!events
        .iter()
        .any(|line| line == "fetch" || line.contains("Fetching")));
}

#[test]
fn rejected_plan_shows_preparation_without_a_write_or_success_report() {
    let fixture = UpdateFixture::new("~> 1.0");
    let result = fixture.run(&[
        "-v",
        "update",
        "--latest",
        "--expect",
        "000000000000000000000000",
    ]);
    assert_eq!(result.status.code(), Some(4));
    assert!(result.stdout.is_empty());
    let messages = String::from_utf8(result.stderr).unwrap();
    assert!(messages.contains("Preparing update"), "{messages}");
    assert!(!messages.contains("Applying update"));
    let preview = fixture.success(&["-v", "update", "--dry-run"]);
    assert!(!String::from_utf8_lossy(&preview.stderr).contains("Applying update"));
    let write = fixture.success(&["-v", "update"]);
    assert!(String::from_utf8_lossy(&write.stderr).contains("Applying update"));
}
