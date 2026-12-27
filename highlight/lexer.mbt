///|
priv enum LexState {
  Normal
  BlockComment
  PyTripleDouble
  PyTripleSingle
  JsTemplate
}

///|
fn is_ident_start(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c == '$'
}

///|
fn is_ident_continue(c : Char) -> Bool {
  is_ident_start(c) || (c >= '0' && c <= '9')
}

///|
fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn is_hex_digit(c : Char) -> Bool {
  is_digit(c) || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
}

///|
fn chars_slice(chars : Array[Char], start : Int32, end : Int32) -> String {
  let buf = StringBuilder()
  for i in start..<end {
    buf.write_char(chars[i])
  }
  buf.to_string()
}

///|
fn push_token(out : Array[Token], kind : TokenKind, text : String) -> Unit {
  if text.is_empty() {
    return
  }
  // Merge adjacent tokens of the exact same kind to keep token streams compact.
  if out.length() > 0 && out[out.length() - 1].kind == kind {
    let prev = out[out.length() - 1]
    out[out.length() - 1] = { kind, text: prev.text + text, }
  } else {
    out.push({ kind, text, })
  }
}

///|
fn supports_c_comments(lang : Language) -> Bool {
  match lang {
    C | Cpp | MoonBit | Java | JavaScript | Rust => true
    Python | Shell | Json | Plain => false
  }
}

///|
fn supports_hash_comments(lang : Language) -> Bool {
  match lang {
    Python | Shell => true
    _ => false
  }
}

///|
fn scan_quoted(chars : Array[Char], start : Int32, quote : Char) -> Int32 {
  let mut i = start + 1
  let n = chars.length()
  while i < n {
    let c = chars[i]
    if c == '\\' && i + 1 < n {
      i += 2
    } else if c == quote {
      return i + 1
    } else {
      i += 1
    }
  }
  n
}

///|
fn scan_number(chars : Array[Char], start : Int32) -> Int32 {
  let n = chars.length()
  let mut i = start
  if i + 1 < n && chars[i] == '0' {
    let next = chars[i + 1]
    if next == 'x' || next == 'X' {
      i += 2
      while i < n && (is_hex_digit(chars[i]) || chars[i] == '_') {
        i += 1
      }
      return i
    } else if next == 'b' || next == 'B' || next == 'o' || next == 'O' {
      i += 2
      while i < n && (is_digit(chars[i]) || chars[i] == '_') {
        i += 1
      }
      return i
    }
  }
  while i < n && (is_digit(chars[i]) || chars[i] == '_') {
    i += 1
  }
  if i + 1 < n && chars[i] == '.' && is_digit(chars[i + 1]) {
    i += 1
    while i < n && (is_digit(chars[i]) || chars[i] == '_') {
      i += 1
    }
  }
  if i < n && (chars[i] == 'e' || chars[i] == 'E') {
    let save = i
    i += 1
    if i < n && (chars[i] == '+' || chars[i] == '-') {
      i += 1
    }
    if i < n && is_digit(chars[i]) {
      while i < n && (is_digit(chars[i]) || chars[i] == '_') {
        i += 1
      }
    } else {
      i = save
    }
  }
  // Optional numeric type suffix (e.g. L, U, UL, f64, u32).
  while i < n &&
        (
          (chars[i] >= 'a' && chars[i] <= 'z') ||
          (chars[i] >= 'A' && chars[i] <= 'Z') ||
          is_digit(chars[i])
        ) {
    i += 1
  }
  i
}

///|
fn tokenize_line(
  line : String,
  lang : Language,
  state : LexState,
) -> (Array[Token], LexState) {
  let chars : Array[Char] = []
  for c in line {
    chars.push(c)
  }
  let n = chars.length()
  let tokens : Array[Token] = []
  let mut i = 0
  let mut cur_state = state

  if lang == Plain {
    if n > 0 {
      tokens.push({ kind: Plain, text: line, })
    }
    return (tokens, Normal)
  }

  while i < n {
    match cur_state {
      BlockComment => {
        let start = i
        let mut closed = false
        while i < n {
          if i + 1 < n && chars[i] == '*' && chars[i + 1] == '/' {
            i += 2
            closed = true
            break
          }
          i += 1
        }
        push_token(tokens, Comment, chars_slice(chars, start, i))
        if closed {
          cur_state = Normal
        }
      }
      PyTripleDouble => {
        let start = i
        let mut closed = false
        while i < n {
          if chars[i] == '\\' && i + 1 < n {
            i += 2
          } else if i + 2 < n &&
            chars[i] == '"' &&
            chars[i + 1] == '"' &&
            chars[i + 2] == '"' {
            i += 3
            closed = true
            break
          } else {
            i += 1
          }
        }
        push_token(tokens, StringLit, chars_slice(chars, start, i))
        if closed {
          cur_state = Normal
        }
      }
      PyTripleSingle => {
        let start = i
        let mut closed = false
        while i < n {
          if chars[i] == '\\' && i + 1 < n {
            i += 2
          } else if i + 2 < n &&
            chars[i] == '\'' &&
            chars[i + 1] == '\'' &&
            chars[i + 2] == '\'' {
            i += 3
            closed = true
            break
          } else {
            i += 1
          }
        }
        push_token(tokens, StringLit, chars_slice(chars, start, i))
        if closed {
          cur_state = Normal
        }
      }
      JsTemplate => {
        let start = i
        let mut closed = false
        while i < n {
          if chars[i] == '\\' && i + 1 < n {
            i += 2
          } else if chars[i] == '`' {
            i += 1
            closed = true
            break
          } else {
            i += 1
          }
        }
        push_token(tokens, StringLit, chars_slice(chars, start, i))
        if closed {
          cur_state = Normal
        }
      }
      Normal => {
        let c = chars[i]
        // Whitespace
        if c == ' ' || c == '\t' {
          let start = i
          while i < n && (chars[i] == ' ' || chars[i] == '\t') {
            i += 1
          }
          push_token(tokens, Plain, chars_slice(chars, start, i))
          continue
        }
        // C-style line comments `//`
        if supports_c_comments(lang) &&
          i + 1 < n &&
          c == '/' &&
          chars[i + 1] == '/' {
          push_token(tokens, Comment, chars_slice(chars, i, n))
          i = n
          continue
        }
        // C-style block comments `/* ... */`
        if supports_c_comments(lang) &&
          i + 1 < n &&
          c == '/' &&
          chars[i + 1] == '*' {
          let start = i
          i += 2
          let mut closed = false
          while i < n {
            if i + 1 < n && chars[i] == '*' && chars[i + 1] == '/' {
              i += 2
              closed = true
              break
            }
            i += 1
          }
          push_token(tokens, Comment, chars_slice(chars, start, i))
          if !closed {
            cur_state = BlockComment
          }
          continue
        }
        // MoonBit `#|` multiline raw string line
        if lang == MoonBit && i + 1 < n && c == '#' && chars[i + 1] == '|' {
          push_token(tokens, StringLit, chars_slice(chars, i, n))
          i = n
          continue
        }
        // Hash comments for Python / Shell
        if supports_hash_comments(lang) && c == '#' {
          push_token(tokens, Comment, chars_slice(chars, i, n))
          i = n
          continue
        }
        // C/C++ preprocessor directives (`#include`, `#define`, etc.)
        if (lang == C || lang == Cpp) && c == '#' {
          let start = i
          i += 1
          while i < n && (chars[i] == ' ' || chars[i] == '\t') {
            i += 1
          }
          while i < n && is_ident_continue(chars[i]) {
            i += 1
          }
          let dir = chars_slice(chars, start, i)
          push_token(tokens, Preprocessor, dir)
          // Highlight `<header.h>` following `#include` as StringLit.
          if dir.contains("include") {
            let ws_start = i
            while i < n && (chars[i] == ' ' || chars[i] == '\t') {
              i += 1
            }
            push_token(tokens, Plain, chars_slice(chars, ws_start, i))
            if i < n && chars[i] == '<' {
              let h_start = i
              while i < n && chars[i] != '>' {
                i += 1
              }
              if i < n {
                i += 1
              }
              push_token(tokens, StringLit, chars_slice(chars, h_start, i))
            }
          }
          continue
        }
        // Decorators / attributes (`@pkg` / `@Override` / `#derive` / `#[...]`)
        if (lang == Python || lang == Java || lang == MoonBit) &&
          c == '@' &&
          i + 1 < n &&
          is_ident_start(chars[i + 1]) {
          let start = i
          i += 1
          while i < n && is_ident_continue(chars[i]) {
            i += 1
          }
          push_token(tokens, Decorator, chars_slice(chars, start, i))
          continue
        }
        if (lang == MoonBit || lang == Rust) && c == '#' {
          let start = i
          i += 1
          if i < n && chars[i] == '[' {
            while i < n && chars[i] != ']' {
              i += 1
            }
            if i < n {
              i += 1
            }
          } else {
            while i < n && is_ident_continue(chars[i]) {
              i += 1
            }
          }
          push_token(tokens, Decorator, chars_slice(chars, start, i))
          continue
        }
        // Python triple-quoted strings
        if lang == Python &&
          i + 2 < n &&
          c == '"' &&
          chars[i + 1] == '"' &&
          chars[i + 2] == '"' {
          let start = i
          i += 3
          let mut closed = false
          while i < n {
            if chars[i] == '\\' && i + 1 < n {
              i += 2
            } else if i + 2 < n &&
              chars[i] == '"' &&
              chars[i + 1] == '"' &&
              chars[i + 2] == '"' {
              i += 3
              closed = true
              break
            } else {
              i += 1
            }
          }
          push_token(tokens, StringLit, chars_slice(chars, start, i))
          if !closed {
            cur_state = PyTripleDouble
          }
          continue
        }
        if lang == Python &&
          i + 2 < n &&
          c == '\'' &&
          chars[i + 1] == '\'' &&
          chars[i + 2] == '\'' {
          let start = i
          i += 3
          let mut closed = false
          while i < n {
            if chars[i] == '\\' && i + 1 < n {
              i += 2
            } else if i + 2 < n &&
              chars[i] == '\'' &&
              chars[i + 1] == '\'' &&
              chars[i + 2] == '\'' {
              i += 3
              closed = true
              break
            } else {
              i += 1
            }
          }
          push_token(tokens, StringLit, chars_slice(chars, start, i))
          if !closed {
            cur_state = PyTripleSingle
          }
          continue
        }
        // JS template strings
        if lang == JavaScript && c == '`' {
          let start = i
          i += 1
          let mut closed = false
          while i < n {
            if chars[i] == '\\' && i + 1 < n {
              i += 2
            } else if chars[i] == '`' {
              i += 1
              closed = true
              break
            } else {
              i += 1
            }
          }
          push_token(tokens, StringLit, chars_slice(chars, start, i))
          if !closed {
            cur_state = JsTemplate
          }
          continue
        }
        // Standard double/single quoted string or char literals (plus MoonBit b"...")
        if (lang == MoonBit || lang == Python || lang == Rust) &&
          (c == 'b' || c == 'r' || c == 'f') &&
          i + 1 < n &&
          (chars[i + 1] == '"' || chars[i + 1] == '\'') {
          let end = scan_quoted(chars, i + 1, chars[i + 1])
          push_token(tokens, StringLit, chars_slice(chars, i, end))
          i = end
          continue
        }
        if c == '"' || (c == '\'' && lang != Json) {
          let end = scan_quoted(chars, i, c)
          let text = chars_slice(chars, i, end)
          // In JSON, keys followed by `:` are styled as Keyword/Decorator vs string value.
          if lang == Json {
            let mut look = end
            while look < n && (chars[look] == ' ' || chars[look] == '\t') {
              look += 1
            }
            let kind = if look < n && chars[look] == ':' {
              Keyword
            } else {
              StringLit
            }
            push_token(tokens, kind, text)
          } else {
            push_token(tokens, StringLit, text)
          }
          i = end
          continue
        }
        // Numeric literals
        if is_digit(c) {
          let end = scan_number(chars, i)
          push_token(tokens, NumberLit, chars_slice(chars, i, end))
          i = end
          continue
        }
        // Identifiers, keywords, built-in types, and function calls
        if is_ident_start(c) {
          let start = i
          i += 1
          while i < n && is_ident_continue(chars[i]) {
            i += 1
          }
          let word = chars_slice(chars, start, i)
          let kind = if is_keyword(lang, word) {
            Keyword
          } else if is_builtin_type(lang, word) {
            TypeName
          } else {
            let mut look = i
            while look < n && (chars[look] == ' ' || chars[look] == '\t') {
              look += 1
            }
            if look < n && chars[look] == '(' {
              Function
            } else {
              Plain
            }
          }
          push_token(tokens, kind, word)
          continue
        }
        // Operators vs punctuation
        match c {
          '+'
          | '-'
          | '*'
          | '/'
          | '%'
          | '='
          | '!'
          | '<'
          | '>'
          | '&'
          | '|'
          | '^'
          | '~'
          | '?' => {
            push_token(tokens, Operator, chars_slice(chars, i, i + 1))
            i += 1
          }
          '(' | ')' | '[' | ']' | '{' | '}' | ',' | ';' | ':' | '.' => {
            push_token(tokens, Punctuation, chars_slice(chars, i, i + 1))
            i += 1
          }
          _ => {
            push_token(tokens, Plain, chars_slice(chars, i, i + 1))
            i += 1
          }
        }
      }
    }
  }
  (tokens, cur_state)
}

///|
/// Highlight `code` using an explicit `language` or automatic language detection.
pub fn highlight(code : String, language? : Language) -> HighlightResult {
  let lang = match language {
    Some(l) => l
    None => detect_language(code)
  }
  let metrics = analyze_metrics(code, lang)
  let (raw_lines, _) = split_lines(code)
  let out_lines : Array[Array[Token]] = []
  let mut state = Normal
  for line in raw_lines {
    let (toks, next_state) = tokenize_line(line, lang, state)
    out_lines.push(toks)
    state = next_state
  }
  { language: lang, metrics, lines: out_lines, }
}
