use super::{BTreeMap, LiteralValue, PrayError, PrayResult};

pub(super) struct LiteralParser<'a> {
    input: &'a str,
    cursor: usize,
}

impl<'a> LiteralParser<'a> {
    pub(super) fn new(input: &'a str) -> Self {
        Self { input, cursor: 0 }
    }

    pub(super) fn is_finished(&self) -> bool {
        self.cursor >= self.input.len()
    }

    pub(super) fn remaining(&self) -> &str {
        &self.input[self.cursor..]
    }

    pub(super) fn skip_whitespace(&mut self) {
        while let Some(character) = self.peek() {
            if character.is_whitespace() {
                self.cursor += character.len_utf8();
            } else {
                break;
            }
        }
    }

    fn peek(&self) -> Option<char> {
        self.remaining().chars().next()
    }

    fn next(&mut self) -> Option<char> {
        let character = self.peek()?;
        self.cursor += character.len_utf8();
        Some(character)
    }

    pub(super) fn parse_value(&mut self) -> PrayResult<LiteralValue> {
        self.skip_whitespace();
        match self.peek() {
            Some(quote @ ('"' | '\'')) => self.parse_string(quote).map(LiteralValue::String),
            Some(':') => self.parse_symbol().map(LiteralValue::Symbol),
            Some('[') => self.parse_array(),
            Some('{') => self.parse_map(),
            Some(character) if character.is_ascii_digit() || character == '-' => {
                self.parse_integer_or_identifier()
            }
            Some(_) => self.parse_identifier(),
            None => Err(PrayError::Parse {
                kind: "literal",
                message: "unexpected end of input".to_string(),
            }),
        }
    }

    fn parse_string(&mut self, quote: char) -> PrayResult<String> {
        self.cursor += quote.len_utf8();
        let rest = self.remaining();
        if let Some((end, delimiter)) = rest.match_indices([quote, '\\']).next() {
            if delimiter.starts_with(quote) {
                let plain = rest[..end].to_owned();
                self.cursor += end + delimiter.len();
                return Ok(plain);
            }
        }
        let mut output = String::new();
        let mut escaped = false;
        while let Some(character) = self.next() {
            if escaped {
                output.push(match character {
                    'n' => '\n',
                    'r' => '\r',
                    't' => '\t',
                    '\\' => '\\',
                    '"' => '"',
                    '\'' => '\'',
                    other => other,
                });
                escaped = false;
                continue;
            }
            if character == '\\' {
                escaped = true;
                continue;
            }
            if character == quote {
                return Ok(output);
            }
            output.push(character);
        }
        Err(PrayError::Parse {
            kind: "literal",
            message: "unterminated string literal".to_string(),
        })
    }

    fn parse_symbol(&mut self) -> PrayResult<String> {
        self.next();
        let mut output = String::new();
        while let Some(character) = self.peek() {
            if character.is_alphanumeric() || matches!(character, '_' | '-' | '.' | '/') {
                output.push(character);
                self.next();
            } else {
                break;
            }
        }
        if output.is_empty() {
            return Err(PrayError::Parse {
                kind: "literal",
                message: "empty symbol".to_string(),
            });
        }
        Ok(output)
    }

    fn parse_array(&mut self) -> PrayResult<LiteralValue> {
        self.next();
        let mut values = Vec::new();
        loop {
            self.skip_whitespace();
            if matches!(self.peek(), Some(']')) {
                self.next();
                break;
            }
            values.push(self.parse_value()?);
            self.skip_whitespace();
            match self.peek() {
                Some(',') => {
                    self.next();
                }
                Some(']') => {
                    self.next();
                    break;
                }
                _ => {
                    return Err(PrayError::Parse {
                        kind: "literal",
                        message: "expected ',' or ']'".to_string(),
                    })
                }
            }
        }
        Ok(LiteralValue::Array(values))
    }

    fn parse_map(&mut self) -> PrayResult<LiteralValue> {
        self.next();
        let mut entries = BTreeMap::new();
        loop {
            self.skip_whitespace();
            if matches!(self.peek(), Some('}')) {
                self.next();
                break;
            }
            let key = self.parse_map_key()?;
            self.skip_whitespace();
            if self.remaining().starts_with("=>") {
                self.next();
                self.next();
            } else if matches!(self.peek(), Some(':')) {
                self.next();
            } else {
                return Err(PrayError::Parse {
                    kind: "literal",
                    message: "expected ':' or '=>' after map key".to_string(),
                });
            }
            let value = self.parse_value()?;
            if entries.insert(key.clone(), value).is_some() {
                return Err(PrayError::Parse {
                    kind: "literal",
                    message: format!("duplicate field {key}"),
                });
            }
            self.skip_whitespace();
            match self.peek() {
                Some(',') => {
                    self.next();
                }
                Some('}') => {
                    self.next();
                    break;
                }
                _ => {
                    return Err(PrayError::Parse {
                        kind: "literal",
                        message: "expected ',' or '}'".to_string(),
                    })
                }
            }
        }
        Ok(LiteralValue::Map(entries))
    }

    fn parse_map_key(&mut self) -> PrayResult<String> {
        self.skip_whitespace();
        match self.peek() {
            Some(quote @ ('"' | '\'')) => self.parse_string(quote),
            Some(':') => self.parse_symbol(),
            Some(character) if is_identifier_start(character) => self.parse_identifier_name(),
            _ => Err(PrayError::Parse {
                kind: "literal",
                message: "invalid map key".to_string(),
            }),
        }
    }

    fn parse_integer_or_identifier(&mut self) -> PrayResult<LiteralValue> {
        let start = self.cursor;
        if matches!(self.peek(), Some('-')) {
            self.next();
        }
        while matches!(self.peek(), Some(character) if character.is_ascii_digit() || character == '_')
        {
            self.next();
        }
        if matches!(self.peek(), Some('.')) {
            return self.parse_identifier_from(start);
        }
        let text = self.input[start..self.cursor].replace('_', "");
        let parsed = text.parse::<i64>().map_err(|error| PrayError::Parse {
            kind: "literal",
            message: error.to_string(),
        })?;
        Ok(LiteralValue::Integer(parsed))
    }

    fn parse_identifier(&mut self) -> PrayResult<LiteralValue> {
        let identifier = self.parse_identifier_name()?;
        match identifier.as_str() {
            "true" => Ok(LiteralValue::Bool(true)),
            "false" => Ok(LiteralValue::Bool(false)),
            "nil" => Ok(LiteralValue::Null),
            other => Ok(LiteralValue::String(other.to_string())),
        }
    }

    fn parse_identifier_name(&mut self) -> PrayResult<String> {
        let start = self.cursor;
        if !matches!(self.peek(), Some(character) if is_identifier_start(character)) {
            return Err(PrayError::Parse {
                kind: "literal",
                message: "expected identifier".to_string(),
            });
        }
        self.next();
        while matches!(self.peek(), Some(character) if is_identifier_continue(character)) {
            self.next();
        }
        Ok(self.input[start..self.cursor].to_string())
    }

    fn parse_identifier_from(&mut self, start: usize) -> PrayResult<LiteralValue> {
        while matches!(self.peek(), Some(character) if is_identifier_continue(character) || character == '.')
        {
            self.next();
        }
        Ok(LiteralValue::String(
            self.input[start..self.cursor].to_string(),
        ))
    }
}

fn is_identifier_start(character: char) -> bool {
    character.is_ascii_alphabetic() || character == '_'
}

fn is_identifier_continue(character: char) -> bool {
    character.is_ascii_alphanumeric() || matches!(character, '_' | '-' | '.' | '/')
}
