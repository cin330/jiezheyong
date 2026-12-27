///|
/// Normalize CRLF (`\r\n`) and lone CR (`\r`) line endings to LF (`\n`).
pub fn normalize_newlines(code : String) -> String {
  code.replace_all(old="\r\n", new="\n").replace_all(old="\r", new="\n")
}

///|
/// Escape HTML special characters (`&`, `<`, `>`, `"`, `'`) to prevent XSS.
pub fn escape_html(text : String) -> String {
  let buf = StringBuilder()
  for c in text {
    match c {
      '&' => buf.write_string("&amp;")
      '<' => buf.write_string("&lt;")
      '>' => buf.write_string("&gt;")
      '"' => buf.write_string("&quot;")
      '\'' => buf.write_string("&#39;")
      _ => buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
/// Reconstruct the normalized source text from the token stream (lossless round-trip check).
pub fn HighlightResult::reconstruct(self : HighlightResult) -> String {
  let buf = StringBuilder()
  for idx in 0..<self.lines.length() {
    for tok in self.lines[idx] {
      buf.write_string(tok.text)
    }
    if idx + 1 < self.lines.length() {
      buf.write_char('\n')
    }
  }
  buf.to_string()
}

///|
/// Render up to `max_lines` (`0` = all lines) as safe HTML `<span>` fragments per line.
pub fn HighlightResult::to_html_lines(
  self : HighlightResult,
  max_lines~ : Int32 = 0,
) -> Array[String] {
  let limit = if max_lines > 0 && max_lines < self.lines.length() {
    max_lines
  } else {
    self.lines.length()
  }
  let out : Array[String] = []
  for i in 0..<limit {
    let buf = StringBuilder()
    for tok in self.lines[i] {
      let cls = tok.kind.css_class()
      let safe = escape_html(tok.text)
      if cls.is_empty() {
        buf.write_string(safe)
      } else {
        buf.write_string("<span class=\"\{cls}\">\{safe}</span>")
      }
    }
    out.push(buf.to_string())
  }
  out
}

///|
fn ansi_code(kind : TokenKind) -> String {
  match kind {
    Keyword => "\u{1b}[35m"
    TypeName => "\u{1b}[36m"
    StringLit => "\u{1b}[32m"
    NumberLit => "\u{1b}[33m"
    Comment => "\u{1b}[90m"
    Preprocessor | Decorator => "\u{1b}[34m"
    Function => "\u{1b}[94m"
    Operator | Punctuation | Plain => ""
  }
}

///|
/// Render up to `max_lines` (`0` = all lines) with ANSI terminal colors and line numbers.
pub fn HighlightResult::to_ansi(
  self : HighlightResult,
  max_lines~ : Int32 = 0,
) -> String {
  let limit = if max_lines > 0 && max_lines < self.lines.length() {
    max_lines
  } else {
    self.lines.length()
  }
  let buf = StringBuilder()
  for i in 0..<limit {
    buf.write_string("\u{1b}[90m\{i + 1} │ \u{1b}[0m")
    for tok in self.lines[i] {
      let code = ansi_code(tok.kind)
      if code.is_empty() {
        buf.write_string(tok.text)
      } else {
        buf.write_string("\{code}\{tok.text}\u{1b}[0m")
      }
    }
    if i + 1 < limit {
      buf.write_char('\n')
    }
  }
  buf.to_string()
}
