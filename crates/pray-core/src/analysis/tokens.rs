use super::{limit, Budget, Document, Settings, MAX_TOKENS};
use crate::PrayResult;

pub(super) struct Spans {
    pub sentence: (usize, usize, usize),
    pub words: Vec<(usize, usize, usize)>,
}

pub(super) struct Sentence {
    pub spans: Option<Box<Spans>>,
    pub line: usize,
    pub words: Vec<String>,
}

fn marker(line: &str) -> bool {
    line.trim()
        .strip_prefix("<!-- pray:")
        .and_then(|s| s.strip_suffix(" -->"))
        .is_some_and(|s| {
            s == "0 ignore-comments"
                || (!s.is_empty() && s.bytes().all(|c| c.is_ascii_alphanumeric()))
        })
}

pub(super) fn sentences(
    doc: &Document,
    s: &Settings,
    budget: &mut Budget,
) -> PrayResult<Vec<Sentence>> {
    let mut result = vec![];
    let mut next_line = 0;
    for (number, line) in doc.text.split_inclusive('\n').enumerate() {
        let mut next_part = next_line;
        next_line += line.len();
        let line = line.strip_suffix('\n').unwrap_or(line);
        if doc.compose && marker(line) {
            continue;
        }
        let mut column = 1;
        for part in line.split_inclusive(['.', '!', '?', '。', '！', '？', '\r']) {
            let mut words = vec![];
            let offset = next_part;
            next_part += part.len();
            let mut spans = s.frequency.as_ref().map(|_| {
                let space = |c: char| c.is_ascii_whitespace() || c == '\u{b}';
                let trimmed = part.trim_start_matches(space);
                let start = offset + part.len() - trimmed.len();
                let raw = trimmed.trim_end_matches(space);
                Box::new(Spans {
                    sentence: (start, start + raw.len(), column + start - offset),
                    words: vec![],
                })
            });
            let mut start = (0, 0);
            let mut word = String::new();
            for (i, ch) in part.char_indices().chain([(part.len(), ' ')]) {
                if ch.is_alphanumeric()
                    || (!word.is_empty() && ('\u{300}'..='\u{36f}').contains(&ch))
                {
                    if word.is_empty() {
                        start = (offset + i, column);
                    }
                    word.push(ch);
                } else if !word.is_empty() {
                    if s.numbers || word.chars().any(char::is_alphabetic) {
                        budget.tokens += 1;
                        if budget.tokens > MAX_TOKENS {
                            return Err(limit());
                        }
                        if let Some(spans) = &mut spans {
                            spans.words.push((start.0, offset + i, start.1));
                        }
                        words.push(if s.case_sensitive {
                            std::mem::take(&mut word)
                        } else {
                            word.chars().flat_map(char::to_lowercase).collect()
                        });
                    }
                    word.clear();
                }
                column += usize::from(i < part.len());
            }
            if !words.is_empty() {
                result.push(Sentence {
                    line: number + 1,
                    spans,
                    words,
                })
            }
        }
    }
    Ok(result)
}
