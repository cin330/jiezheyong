///|
/// Programming or data language supported by the detector and lexical highlighter.
#derive(Eq, @debug.Debug, @json.ToJson)
pub(all) enum Language {
  C
  Cpp
  MoonBit
  Python
  Java
  JavaScript
  Rust
  Shell
  Json
  Plain
}

///|
/// Return the canonical lowercase identifier (suitable for Markdown fenced code blocks).
pub fn Language::id(self : Language) -> String {
  match self {
    C => "c"
    Cpp => "cpp"
    MoonBit => "moonbit"
    Python => "python"
    Java => "java"
    JavaScript => "javascript"
    Rust => "rust"
    Shell => "shell"
    Json => "json"
    Plain => "text"
  }
}

///|
/// Return a compact display badge label.
pub fn Language::label(self : Language) -> String {
  match self {
    C => "C"
    Cpp => "C++"
    MoonBit => "MoonBit"
    Python => "Python"
    Java => "Java"
    JavaScript => "JS/TS"
    Rust => "Rust"
    Shell => "Shell"
    Json => "JSON"
    Plain => "Code"
  }
}

///|
/// Return a standard file extension (without leading dot) for exported snippets.
pub fn Language::file_ext(self : Language) -> String {
  match self {
    C => "c"
    Cpp => "cpp"
    MoonBit => "mbt"
    Python => "py"
    Java => "java"
    JavaScript => "js"
    Rust => "rs"
    Shell => "sh"
    Json => "json"
    Plain => "txt"
  }
}

///|
/// Parse a language identifier or common alias into a `Language`.
pub fn Language::parse(name : String) -> Language {
  match name.trim().to_lower() {
    "c" | "h" => C
    "cpp" | "c++" | "cc" | "cxx" | "hpp" => Cpp
    "moonbit" | "mbt" => MoonBit
    "python" | "py" => Python
    "java" => Java
    "javascript" | "js" | "ts" | "typescript" | "jsx" | "tsx" => JavaScript
    "rust" | "rs" => Rust
    "shell" | "sh" | "bash" | "zsh" => Shell
    "json" => Json
    _ => Plain
  }
}

///|
/// Lexical token category emitted by the highlighter.
#derive(Eq, @debug.Debug, @json.ToJson)
pub(all) enum TokenKind {
  Plain
  Keyword
  TypeName
  StringLit
  NumberLit
  Comment
  Preprocessor
  Operator
  Function
  Punctuation
  Decorator
}

///|
/// CSS suffix used by HTML rendering (`""` for plain text).
pub fn TokenKind::css_class(self : TokenKind) -> String {
  match self {
    Plain => ""
    Keyword => "keyword"
    TypeName => "type"
    StringLit => "literal"
    NumberLit => "number-lit"
    Comment => "comment"
    Preprocessor => "preproc"
    Operator => "operator"
    Function => "func"
    Punctuation => "punct"
    Decorator => "decorator"
  }
}

///|
/// A single lexical token carrying its exact source text slice.
#derive(Eq, @debug.Debug, @json.ToJson)
pub struct Token {
  kind : TokenKind
  text : String
}

///|
/// Detected indentation convention of a code snippet.
#derive(Eq, @debug.Debug, @json.ToJson)
pub(all) enum IndentStyle {
  None
  Spaces(Int32)
  Tabs
  Mixed
}

///|
/// Structural code metrics computed alongside syntax highlighting.
#derive(Eq, @debug.Debug, @json.ToJson)
pub struct CodeMetrics {
  language : Language
  line_count : Int32
  non_empty_lines : Int32
  max_line_length : Int32
  indent_style : IndentStyle
  has_crlf : Bool
}

///|
/// Complete lexical highlighting result organized by source line.
#derive(Eq, @debug.Debug, @json.ToJson)
pub struct HighlightResult {
  language : Language
  metrics : CodeMetrics
  lines : Array[Array[Token]]
}
