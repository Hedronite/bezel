//! RFC 8259 JSON parser. Stdlib only; duplicate keys fail closed.

use std::char;

const MAX_DEPTH: usize = 64;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum JsonValue {
    Null,
    Bool(bool),
    Number(String),
    String(String),
    Array(Vec<JsonValue>),
    Object(Vec<(String, JsonValue)>),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum JsonError {
    UnexpectedEof,
    UnexpectedChar,
    InvalidEscape,
    InvalidNumber,
    InvalidUtf16,
    DuplicateKey,
    DepthExceeded,
    TrailingGarbage,
}

pub fn parse_json(input: &str) -> Result<JsonValue, JsonError> {
    let mut p = Parser::new(input.as_bytes());
    let value = p.parse_value(0)?;
    p.skip_ws();
    if p.pos < p.bytes.len() {
        return Err(JsonError::TrailingGarbage);
    }
    Ok(value)
}

struct Parser<'a> {
    bytes: &'a [u8],
    pos: usize,
}

impl<'a> Parser<'a> {
    fn new(bytes: &'a [u8]) -> Self {
        Self { bytes, pos: 0 }
    }

    fn peek(&self) -> Option<u8> {
        self.bytes.get(self.pos).copied()
    }

    fn bump(&mut self) -> Option<u8> {
        let b = self.bytes.get(self.pos).copied()?;
        self.pos += 1;
        Some(b)
    }

    fn skip_ws(&mut self) {
        while let Some(b) = self.peek() {
            if matches!(b, b' ' | b'\t' | b'\n' | b'\r') {
                self.pos += 1;
            } else {
                break;
            }
        }
    }

    fn parse_value(&mut self, depth: usize) -> Result<JsonValue, JsonError> {
        if depth > MAX_DEPTH {
            return Err(JsonError::DepthExceeded);
        }
        self.skip_ws();
        match self.peek() {
            Some(b'n') => self.parse_literal("null", JsonValue::Null),
            Some(b't') => self.parse_literal("true", JsonValue::Bool(true)),
            Some(b'f') => self.parse_literal("false", JsonValue::Bool(false)),
            Some(b'"') => {
                self.bump();
                let s = self.parse_string_body()?;
                Ok(JsonValue::String(s))
            }
            Some(b'{') => self.parse_object(depth),
            Some(b'[') => self.parse_array(depth),
            Some(b'0'..=b'9' | b'-') => self.parse_number(),
            Some(_) => Err(JsonError::UnexpectedChar),
            None => Err(JsonError::UnexpectedEof),
        }
    }

    fn parse_literal(&mut self, word: &str, value: JsonValue) -> Result<JsonValue, JsonError> {
        let start = self.pos;
        for &b in word.as_bytes() {
            if self.bytes.get(self.pos) != Some(&b) {
                self.pos = start;
                return Err(JsonError::UnexpectedChar);
            }
            self.pos += 1;
        }
        Ok(value)
    }

    fn parse_number(&mut self) -> Result<JsonValue, JsonError> {
        let start = self.pos;
        if self.peek() == Some(b'-') {
            self.bump();
        }
        match self.peek() {
            Some(b'0') => {
                self.bump();
            }
            Some(b'1'..=b'9') => {
                while matches!(self.peek(), Some(b'0'..=b'9')) {
                    self.bump();
                }
            }
            _ => return Err(JsonError::InvalidNumber),
        }
        if self.peek() == Some(b'.') {
            self.bump();
            if !matches!(self.peek(), Some(b'0'..=b'9')) {
                return Err(JsonError::InvalidNumber);
            }
            while matches!(self.peek(), Some(b'0'..=b'9')) {
                self.bump();
            }
        }
        if matches!(self.peek(), Some(b'e' | b'E')) {
            self.bump();
            if matches!(self.peek(), Some(b'+' | b'-')) {
                self.bump();
            }
            if !matches!(self.peek(), Some(b'0'..=b'9')) {
                return Err(JsonError::InvalidNumber);
            }
            while matches!(self.peek(), Some(b'0'..=b'9')) {
                self.bump();
            }
        }
        let end = self.pos;
        let num = std::str::from_utf8(&self.bytes[start..end])
            .map_err(|_| JsonError::InvalidNumber)?;
        Ok(JsonValue::Number(num.to_string()))
    }

    fn parse_array(&mut self, depth: usize) -> Result<JsonValue, JsonError> {
        self.bump(); // [
        self.skip_ws();
        let mut items = Vec::new();
        if self.peek() == Some(b']') {
            self.bump();
            return Ok(JsonValue::Array(items));
        }
        loop {
            items.push(self.parse_value(depth + 1)?);
            self.skip_ws();
            match self.peek() {
                Some(b',') => {
                    self.bump();
                    self.skip_ws();
                }
                Some(b']') => {
                    self.bump();
                    break;
                }
                _ => return Err(JsonError::UnexpectedChar),
            }
        }
        Ok(JsonValue::Array(items))
    }

    fn parse_object(&mut self, depth: usize) -> Result<JsonValue, JsonError> {
        self.bump(); // {
        self.skip_ws();
        let mut pairs = Vec::new();
        if self.peek() == Some(b'}') {
            self.bump();
            return Ok(JsonValue::Object(pairs));
        }
        loop {
            if self.peek() != Some(b'"') {
                return Err(JsonError::UnexpectedChar);
            }
            self.bump();
            let key = self.parse_string_body()?;
            self.skip_ws();
            if self.peek() != Some(b':') {
                return Err(JsonError::UnexpectedChar);
            }
            self.bump();
            self.skip_ws();
            if pairs.iter().any(|(k, _)| k == &key) {
                return Err(JsonError::DuplicateKey);
            }
            let val = self.parse_value(depth + 1)?;
            pairs.push((key, val));
            self.skip_ws();
            match self.peek() {
                Some(b',') => {
                    self.bump();
                    self.skip_ws();
                }
                Some(b'}') => {
                    self.bump();
                    break;
                }
                _ => return Err(JsonError::UnexpectedChar),
            }
        }
        Ok(JsonValue::Object(pairs))
    }

    fn parse_string_body(&mut self) -> Result<String, JsonError> {
        let mut out = String::new();
        loop {
            match self.bump() {
                Some(b'"') => return Ok(out),
                Some(b'\\') => {
                    let esc = self.bump().ok_or(JsonError::InvalidEscape)?;
                    match esc {
                        b'"' => out.push('"'),
                        b'\\' => out.push('\\'),
                        b'/' => out.push('/'),
                        b'b' => out.push('\u{8}'),
                        b'f' => out.push('\u{c}'),
                        b'n' => out.push('\n'),
                        b'r' => out.push('\r'),
                        b't' => out.push('\t'),
                        b'u' => {
                            let unit = self.parse_u16_hex()?;
                            if (0xD800..=0xDBFF).contains(&unit) {
                                if self.bump() != Some(b'\\') || self.bump() != Some(b'u') {
                                    return Err(JsonError::InvalidUtf16);
                                }
                                let low = self.parse_u16_hex()?;
                                if !(0xDC00..=0xDFFF).contains(&low) {
                                    return Err(JsonError::InvalidUtf16);
                                }
                                let cp = ((unit as u32 - 0xD800) << 10) + (low as u32 - 0xDC00) + 0x1_0000;
                                if let Some(ch) = char::from_u32(cp) {
                                    out.push(ch);
                                } else {
                                    return Err(JsonError::InvalidUtf16);
                                }
                            } else if (0xDC00..=0xDFFF).contains(&unit) {
                                return Err(JsonError::InvalidUtf16);
                            } else if let Some(ch) = char::from_u32(unit as u32) {
                                out.push(ch);
                            } else {
                                return Err(JsonError::InvalidUtf16);
                            }
                        }
                        _ => return Err(JsonError::InvalidEscape),
                    }
                }
                Some(b) if b.is_ascii() => {
                    if b < 0x20 {
                        return Err(JsonError::UnexpectedChar);
                    }
                    out.push(b as char);
                }
                Some(_) => {
                    self.pos -= 1;
                    out.push(self.parse_utf8_char()?);
                }
                None => return Err(JsonError::UnexpectedEof),
            }
        }
    }

    fn parse_utf8_char(&mut self) -> Result<char, JsonError> {
        let start = self.pos;
        let rest = std::str::from_utf8(&self.bytes[start..]).map_err(|_| JsonError::UnexpectedChar)?;
        let ch = rest.chars().next().ok_or(JsonError::UnexpectedEof)?;
        if (ch as u32) < 0x20 {
            return Err(JsonError::UnexpectedChar);
        }
        self.pos += ch.len_utf8();
        Ok(ch)
    }

    fn parse_u16_hex(&mut self) -> Result<u16, JsonError> {
        let mut value = 0u16;
        for _ in 0..4 {
            let b = self.bump().ok_or(JsonError::InvalidEscape)?;
            let digit = match b {
                b'0'..=b'9' => b - b'0',
                b'a'..=b'f' => b - b'a' + 10,
                b'A'..=b'F' => b - b'A' + 10,
                _ => return Err(JsonError::InvalidEscape),
            };
            value = (value << 4) | u16::from(digit);
        }
        Ok(value)
    }
}

pub fn object_get_string<'a>(obj: &'a [(String, JsonValue)], key: &str) -> Option<String> {
    obj.iter().find(|(k, _)| k == key).and_then(|(_, v)| {
        if let JsonValue::String(s) = v {
            Some(s.clone())
        } else {
            None
        }
    })
}

pub fn object_get_object<'a>(
    obj: &'a [(String, JsonValue)],
    keys: &[&str],
) -> Option<&'a [(String, JsonValue)]> {
    for key in keys {
        if let Some((_, JsonValue::Object(inner))) = obj.iter().find(|(k, _)| k == key) {
            return Some(inner);
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_primitives_and_array() {
        assert_eq!(parse_json("null").unwrap(), JsonValue::Null);
        assert_eq!(parse_json("true").unwrap(), JsonValue::Bool(true));
        assert_eq!(parse_json("42").unwrap(), JsonValue::Number("42".into()));
        assert_eq!(
            parse_json(r#""hi\n""#).unwrap(),
            JsonValue::String("hi\n".into())
        );
        assert_eq!(
            parse_json("[1,true,null]").unwrap(),
            JsonValue::Array(vec![
                JsonValue::Number("1".into()),
                JsonValue::Bool(true),
                JsonValue::Null,
            ])
        );
    }

    #[test]
    fn rejects_duplicate_keys() {
        assert_eq!(
            parse_json(r#"{"a":1,"a":2}"#).unwrap_err(),
            JsonError::DuplicateKey
        );
    }

    #[test]
    fn rejects_trailing_garbage() {
        assert_eq!(parse_json("{}x").unwrap_err(), JsonError::TrailingGarbage);
    }

    #[test]
    fn depth_limit_enforced() {
        let mut ok = String::from("0");
        for _ in 0..64 {
            ok = format!(r#"{{"a":{ok}}}"#);
        }
        assert!(parse_json(&ok).is_ok());
        let mut bad = String::from("0");
        for _ in 0..65 {
            bad = format!(r#"{{"a":{bad}}}"#);
        }
        assert_eq!(parse_json(&bad).unwrap_err(), JsonError::DepthExceeded);
    }

    #[test]
    fn utf16_surrogate_pair_decodes() {
        // U+1F600 grinning face
        let raw = r#""\uD83D\uDE00""#;
        assert_eq!(parse_json(raw).unwrap(), JsonValue::String("😀".into()));
    }

    #[test]
    fn lone_surrogate_rejected() {
        assert_eq!(
            parse_json(r#""\uD800""#).unwrap_err(),
            JsonError::InvalidUtf16
        );
    }

    #[test]
    fn allows_unescaped_utf8_in_strings() {
        assert_eq!(
            parse_json("\"café\"").unwrap(),
            JsonValue::String("café".into())
        );
    }

    #[test]
    fn escaped_quote_in_string() {
        assert_eq!(
            parse_json(r#""a\"b""#).unwrap(),
            JsonValue::String(r#"a"b"#.into())
        );
    }
}
#[cfg(kani)]
mod kani_proofs {
    use super::{parse_json, JsonError};

    #[kani::proof]
    fn duplicate_keys_fail_closed() {
        assert!(matches!(
            parse_json(r#"{"k":1,"k":2}"#),
            Err(JsonError::DuplicateKey)
        ));
    }

    #[kani::proof]
    fn trailing_garbage_fails_closed() {
        assert!(matches!(
            parse_json("{}!"),
            Err(JsonError::TrailingGarbage)
        ));
    }
}
