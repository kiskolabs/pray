use crate::{PrayError, PrayResult};
use serde::{Deserialize, Serialize};
use std::borrow::Cow;
use std::collections::BTreeMap;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum LiteralValue {
    String(String),
    Symbol(String),
    Bool(bool),
    Null,
    Integer(i64),
    Array(Vec<LiteralValue>),
    Map(BTreeMap<String, LiteralValue>),
}

impl LiteralValue {
    pub fn as_string(&self) -> Option<&str> {
        match self {
            Self::String(value) | Self::Symbol(value) => Some(value),
            _ => None,
        }
    }

    pub fn as_bool(&self) -> Option<bool> {
        match self {
            Self::Bool(value) => Some(*value),
            _ => None,
        }
    }

    pub fn as_integer(&self) -> Option<i64> {
        match self {
            Self::Integer(value) => Some(*value),
            _ => None,
        }
    }

    pub fn as_array(&self) -> Option<&[LiteralValue]> {
        match self {
            Self::Array(values) => Some(values),
            _ => None,
        }
    }

    pub fn as_map(&self) -> Option<&BTreeMap<String, LiteralValue>> {
        match self {
            Self::Map(values) => Some(values),
            _ => None,
        }
    }
}

pub fn split_top_level(input: &str, separator: char) -> Vec<String> {
    let mut output = Vec::new();
    let mut start = 0usize;
    let mut depth = 0i32;
    let mut quote: Option<char> = None;
    let mut escaped = false;

    for (index, character) in input.char_indices() {
        if let Some(quote_char) = quote {
            if escaped {
                escaped = false;
            } else if character == '\\' {
                escaped = true;
            } else if character == quote_char {
                quote = None;
            }
            continue;
        }

        match character {
            '"' | '\'' => quote = Some(character),
            '[' | '{' | '(' => depth += 1,
            ']' | '}' | ')' => depth -= 1,
            _ if character == separator && depth == 0 => {
                output.push(input[start..index].trim().to_string());
                start = index + character.len_utf8();
            }
            _ => {}
        }
    }

    if start < input.len() {
        output.push(input[start..].trim().to_string());
    }

    output
        .into_iter()
        .filter(|segment| !segment.is_empty())
        .collect()
}

pub fn find_top_level(input: &str, token: &str) -> Option<usize> {
    let mut depth = 0i32;
    let mut quote: Option<char> = None;
    let mut escaped = false;

    for (byte_index, character) in input.char_indices() {
        if let Some(quote_char) = quote {
            if escaped {
                escaped = false;
            } else if character == '\\' {
                escaped = true;
            } else if character == quote_char {
                quote = None;
            }
            continue;
        }

        match character {
            '"' | '\'' => quote = Some(character),
            '[' | '{' | '(' => depth += 1,
            ']' | '}' | ')' => depth -= 1,
            _ if depth == 0 && input[byte_index..].starts_with(token) => return Some(byte_index),
            _ => {}
        }
    }
    None
}

pub fn is_balanced(input: &str) -> bool {
    let mut depth = 0i32;
    let mut quote: Option<char> = None;
    let mut escaped = false;

    for character in input.chars() {
        if let Some(quote_char) = quote {
            if escaped {
                escaped = false;
            } else if character == '\\' {
                escaped = true;
            } else if character == quote_char {
                quote = None;
            }
            continue;
        }

        match character {
            '"' | '\'' => quote = Some(character),
            '[' | '{' | '(' => depth += 1,
            ']' | '}' | ')' => depth -= 1,
            _ => {}
        }
    }

    depth == 0 && quote.is_none()
}

pub fn parse_literal(input: &str) -> PrayResult<LiteralValue> {
    let mut parser = LiteralParser::new(input);
    let value = parser.parse_value()?;
    parser.skip_whitespace();
    if !parser.is_finished() {
        return Err(PrayError::Parse {
            kind: "literal",
            message: format!("unexpected trailing input near {:?}", parser.remaining()),
        });
    }
    Ok(value)
}

pub fn parse_literal_map(input: &str) -> PrayResult<BTreeMap<String, LiteralValue>> {
    match parse_literal(input)? {
        LiteralValue::Map(entries) => Ok(entries),
        other => Err(PrayError::Parse {
            kind: "literal",
            message: format!("expected map literal, found {:?}", other),
        }),
    }
}

pub fn parse_literal_array(input: &str) -> PrayResult<Vec<LiteralValue>> {
    match parse_literal(input)? {
        LiteralValue::Array(entries) => Ok(entries),
        other => Err(PrayError::Parse {
            kind: "literal",
            message: format!("expected array literal, found {:?}", other),
        }),
    }
}

#[path = "literal_parser.rs"]
mod parser;
use parser::LiteralParser;

pub fn prepare_parser_lines(text: &str) -> Vec<Cow<'_, str>> {
    text.lines().map(prepare_parser_line).collect()
}

fn prepare_parser_line(line: &str) -> Cow<'_, str> {
    trim_end_cow(strip_line_comment(line))
}

pub fn strip_line_comment(line: &str) -> Cow<'_, str> {
    let mut quote: Option<char> = None;
    let mut escaped = false;
    for (index, character) in line.char_indices() {
        if let Some(quote_char) = quote {
            if escaped {
                escaped = false;
            } else if character == '\\' {
                escaped = true;
            } else if character == quote_char {
                quote = None;
            }
            continue;
        }
        match character {
            '"' | '\'' => quote = Some(character),
            '#' => return Cow::Borrowed(&line[..index]),
            _ => {}
        }
    }
    Cow::Borrowed(line)
}

fn trim_end_cow<'a>(value: Cow<'a, str>) -> Cow<'a, str> {
    match value {
        Cow::Borrowed(slice) => {
            let trimmed = slice.trim_end();
            if trimmed.len() == slice.len() {
                Cow::Borrowed(slice)
            } else {
                Cow::Owned(trimmed.to_string())
            }
        }
        Cow::Owned(mut owned) => {
            let trimmed_len = owned.trim_end().len();
            owned.truncate(trimmed_len);
            Cow::Owned(owned)
        }
    }
}
