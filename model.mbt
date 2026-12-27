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
/// Current persisted `index.json` schema version.
pub const IndexVersion : Int32 = 2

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
/// A single inbox entry received from a phone browser, enriched with
/// image dimensions, detected code language, line count, and SHA-256 fingerprint.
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
  width : Int32
  height : Int32
  lang : String
  lines : Int32
  sha256 : String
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
/// Inspect PNG or JPEG image bytes with full chunk/CRC/EXIF/pixel-bomb validation.
pub fn inspect_image(data : Bytes) -> @imgcheck.ImageInfo raise Problem {
  @imgcheck.inspect(data, limits=@imgcheck.CheckLimits::new(max_bytes=MaxImage)) catch {
    err => raise Reject(err.http_status(), err.summary())
  }
}

///|
/// Validate image size and full container structure, returning `"png"` or `"jpg"`.
pub fn image_ext(data : Bytes) -> String raise Problem {
  inspect_image(data).format.ext()
}

///|
fn count_lines(text : String) -> Int32 {
  let mut n = 1
  for c in text {
    if c == '\n' {
      n += 1
    }
  }
  n
}

///|
/// Validate raw upload bytes and build a new `Item` with server-generated ID,
/// timestamp, image dimensions or code language detection, and SHA-256 digest.
pub fn make_item(key : String, mode : String, data : Bytes) -> Item raise {
  guard valid_id(key) else { raise Reject(400, "请求编号无效") }
  let size = data.length()
  let id = token(16)
  let received = @env.now().reinterpret_as_int64()
  let digest = @archive.sha256_hex(data[:])
  if mode == "image" {
    let info = inspect_image(data)
    return {
      id,
      key,
      received,
      size,
      kind: "image",
      text: "",
      host: "",
      ext: info.format.ext(),
      done: false,
      width: info.display_width,
      height: info.display_height,
      lang: "",
      lines: 0,
      sha256: digest,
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
  let lang = if kind == "code" {
    @highlight.detect_language(text).id()
  } else {
    ""
  }
  let lines = count_lines(text)
  {
    id,
    key,
    received,
    size,
    kind,
    text,
    host,
    ext: "",
    done: false,
    width: 0,
    height: 0,
    lang,
    lines,
    sha256: digest,
  }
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

///|
/// Mark all currently pending items as completed, returning `(updated_items, count)`.
pub fn mark_all_done(items : Array[Item]) -> (Array[Item], Int32) {
  let next : Array[Item] = []
  let mut changed = 0
  for item in items {
    if !item.done {
      next.push({ ..item, done: true, })
      changed += 1
    } else {
      next.push(item)
    }
  }
  (next, changed)
}

///|
/// Remove all completed items, returning `(remaining_items, removed_items)`.
pub fn clear_completed(items : Array[Item]) -> (Array[Item], Array[Item]) {
  let keep : Array[Item] = []
  let removed : Array[Item] = []
  for item in items {
    if item.done {
      removed.push(item)
    } else {
      keep.push(item)
    }
  }
  (keep, removed)
}

///|
/// Filter items by optional case-insensitive search query, kind, and completion status.
pub fn filter_items(
  items : Array[Item],
  query~ : String = "",
  kind~ : String = "",
  done? : Bool,
) -> Array[Item] {
  let q = query.trim().to_lower()
  let out : Array[Item] = []
  for item in items {
    if done is Some(want_done) && item.done != want_done {
      continue
    }
    if !kind.is_empty() && item.kind != kind {
      continue
    }
    if !q.is_empty() {
      let matched = item.text.to_lower().contains(q) ||
        item.host.to_lower().contains(q) ||
        item.lang.to_lower().contains(q) ||
        item.ext.to_lower().contains(q) ||
        item.kind.to_lower().contains(q)
      if !matched {
        continue
      }
    }
    out.push(item)
  }
  out
}
