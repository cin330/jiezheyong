///|
/// Maximum number of items kept across pending and completed lists.
pub const Capacity : Int32 = 20

///|
/// Maximum UTF-8 byte length for a text, link, or code item (64 KiB).
pub const MaxText : Int32 = 65536

///|
/// Maximum byte length for a PNG or JPEG screenshot (10 MiB).
pub const MaxImage : Int32 = 10485760

///|
/// Application error carrying an HTTP status code and user-facing message.
pub suberror Problem {
  Reject(Int32, String)
}

///|
/// Return the HTTP status code associated with a `Problem`.
pub fn Problem::status(self : Problem) -> Int32 {
  match self {
    Reject(code, _) => code
  }
}

///|
/// Return the user-facing message associated with a `Problem`.
pub fn Problem::message(self : Problem) -> String {
  match self {
    Reject(_, msg) => msg
  }
}

///|
/// A single inbox entry received from a phone browser.
#derive(ToJson, FromJson, Eq)
pub struct Item {
  id : String
  key : String
  received : Int64
  kind : String
  text : String
  host : String
  ext : String
  size : Int32
  done : Bool
}

///|
/// Persisted JSON snapshot format stored in `index.json`.
#derive(ToJson, FromJson)
pub struct Index {
  version : Int32
  items : Array[Item]
}

///|
/// Generate a lowercase hexadecimal random token of `n` random bytes.
pub fn token(n : Int32) -> String raise {
  guard @env.rand(n) is Some(data) else { fail("系统随机源不可用") }
  @hex.encode(data)
}

///|
/// Generate a 6-digit temporary numeric passcode (leading zeros preserved).
pub fn passcode() -> String raise {
  guard @env.rand(6) is Some(data) else { fail("系统随机源不可用") }
  let mut s = ""
  for b in data {
    s = s + (b.to_int() % 10).to_string()
  }
  s
}

///|
/// Check whether `value` is a valid 32-character lowercase hexadecimal ID.
pub fn valid_id(value : String) -> Bool {
  value.length() == 32 &&
  value.iter().all(c => c.is_ascii_hexdigit() && !c.is_ascii_uppercase())
}

///|
/// Classify text into `("code", "")`, `("link", host)`, or `("text", "")`.
///
/// Only a standalone HTTP/HTTPS URL without userinfo, whitespace, control
/// characters, or backslashes is recognized as a link. Manual code marking
/// always takes precedence.
pub fn classify(text : String, code : Bool) -> (String, String) {
  if code {
    return ("code", "")
  }
  let s = text.trim()
  if s.iter().any(c => c.is_whitespace() || c.is_ascii_control() || c == '\\') {
    return ("text", "")
  }
  let url = @url.parse(s) catch { _ => return ("text", "") }
  guard url.scheme is Some(scheme) &&
    url.host is Some(host) &&
    host != "" &&
    url.userinfo is None &&
    (scheme.to_lower() == "https" || scheme.to_lower() == "http") else {
    return ("text", "")
  }
  ("link", host)
}

///|
/// Validate image size and file signature, returning `"png"` or `"jpg"`.
pub fn image_ext(data : Bytes) -> String raise Problem {
  guard data.length() <= MaxImage else {
    raise Reject(413, "截图超过 10 MiB")
  }
  if data.length() >= 45 &&
    data.has_prefix(b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR") &&
    data.has_suffix(b"IEND\xaeB\x60\x82") {
    "png"
  } else if data.length() >= 16 &&
    data.has_prefix(b"\xff\xd8\xff") &&
    data.has_suffix(b"\xff\xd9") {
    "jpg"
  } else {
    raise Reject(415, "请选择完整的 PNG 或 JPEG 图片")
  }
}

///|
/// Validate raw upload bytes and build a new `Item` with server-generated ID and timestamp.
pub fn make_item(key : String, mode : String, data : Bytes) -> Item raise {
  guard valid_id(key) else { raise Reject(400, "请求编号无效") }
  let size = data.length()
  let id = token(16)
  let received = @env.now().reinterpret_as_int64()
  if mode == "image" {
    let ext = image_ext(data)
    return {
      id,
      key,
      received,
      size,
      kind: "image",
      text: "",
      host: "",
      ext,
      done: false,
    }
  }
  guard mode == "text" || mode == "code" else {
    raise Reject(400, "类型无效")
  }
  guard size <= MaxText else { raise Reject(413, "文本超过 64 KiB") }
  let text = @utf8.decode(data, ignore_bom=false) catch {
    _ => raise Reject(400, "文本应为 UTF-8")
  }
  guard !text.trim().is_empty() else { raise Reject(400, "请先输入内容") }
  let (kind, host) = classify(text, mode == "code")
  { id, key, received, size, kind, text, host, ext: "", done: false, }
}

///|
/// Append `item` to a copy of `items`, enforcing the 20-item capacity policy.
///
/// When full, the earliest received completed item is evicted and returned.
/// If all 20 items are still pending, raises `Reject(409, ...)`.
pub fn insert_item(
  items : Array[Item],
  item : Item,
) -> (Array[Item], Item?) raise Problem {
  let next = items.copy()
  let mut evicted = None
  if next.length() >= Capacity {
    guard next.search_by(i => i.done) is Some(pos) else {
      raise Reject(
        409, "20 条都待处理，请先在电脑完成或删除一条，再重试",
      )
    }
    evicted = Some(next.remove(pos))
  }
  next.push(item)
  (next, evicted)
}

///|
/// Apply a state transition (`"done"`, `"restore"`, or `"delete"`) to the item with `id`.
pub fn change(
  items : Array[Item],
  id : String,
  action : String,
) -> (Array[Item], Item?) raise Problem {
  guard items.search_by(i => i.id == id) is Some(pos) else {
    raise Reject(404, "记录已移除")
  }
  let next = items.copy()
  let old = next[pos]
  match action {
    "delete" => (next, Some(next.remove(pos)))
    "done" | "restore" => {
      next[pos] = { ..old, done: action == "done", }
      (next, None)
    }
    _ => raise Reject(400, "操作无效")
  }
}
