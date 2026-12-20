use pray_core::{PrayError, PrayResult};
use std::cell::RefCell;
use std::io::{self, Write};

#[derive(Default)]
struct Report {
    text: String,
    required: bool,
}

// Project commands and their journals run synchronously on the invoking thread.
thread_local! {
    static PENDING: RefCell<Option<Report>> = const { RefCell::new(None) };
}

pub(crate) fn after_commit<T>(transaction: impl FnOnce() -> PrayResult<T>) -> PrayResult<T> {
    PENDING.set(Some(Report::default()));
    let result = transaction();
    let report = PENDING.take();
    let value = result?;
    if let Some(report) = report.filter(|report| !report.text.is_empty()) {
        let mut stdout = io::stdout().lock();
        let write = stdout
            .write_all(report.text.as_bytes())
            .and_then(|_| stdout.flush());
        if let Err(error) = write {
            if report.required || error.kind() != io::ErrorKind::BrokenPipe {
                return Err(PrayError::Io(io::Error::new(
                    error.kind(),
                    format!("Changes saved, but writing the report failed: {error}"),
                )));
            }
        }
    }
    Ok(value)
}

pub(crate) fn data_line(text: &str) -> io::Result<()> {
    write_line(text, true)
}

pub(crate) fn status_line(text: &str) {
    let _ = write_line(text, false);
}

fn write_line(text: &str, required: bool) -> io::Result<()> {
    PENDING.with_borrow_mut(|pending| {
        if let Some(report) = pending {
            report.required |= required;
            report.text.push_str(text);
            report.text.push('\n');
            Ok(())
        } else {
            writeln!(io::stdout().lock(), "{text}")
        }
    })
}
