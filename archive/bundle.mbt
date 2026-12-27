///|
/// Item descriptor passed to the Markdown and ZIP bundle exporters.
pub struct BundleItem {
  id : String
  kind : String
  received : Int64
  done : Bool
  text : String
  host : String
  lang : String
  ext : String
  width : Int32
  height : Int32
  image_data : Bytes?
}

///|
/// Construct a `BundleItem`.
pub fn BundleItem::new(
  id~ : String,
  kind~ : String,
  received~ : Int64,
  done~ : Bool,
  text~ : String,
  host~ : String,
  lang~ : String,
  ext~ : String,
  width~ : Int32,
  height~ : Int32,
  image_data~ : Bytes?,
) -> BundleItem {
  {
    id,
    kind,
    received,
    done,
    text,
    host,
    lang,
    ext,
    width,
    height,
    image_data,
  }
}

///|
fn two_digits(n : Int32) -> String {
  if n < 10 {
    "0\{n}"
  } else {
    n.to_string()
  }
}

///|
fn lang_file_ext(lang : String) -> String {
  match lang {
    "c" => "c"
    "cpp" => "cpp"
    "moonbit" => "mbt"
    "python" => "py"
    "java" => "java"
    "javascript" => "js"
    "rust" => "rs"
    "shell" => "sh"
    "json" => "json"
    _ => "txt"
  }
}

///|
/// Build a structured Markdown summary document for a list of inbox items.
pub fn build_markdown_report(
  items : Array[BundleItem],
  title~ : String = "接着用 · 导出归档",
) -> String {
  let buf = StringBuilder()
  buf.write_string("# \{title}\n\n")
  buf.write_string("共导出 **\{items.length()}** 条记录。\n\n")
  for idx in 0..<items.length() {
    let item = items[idx]
    let seq = two_digits(idx + 1)
    let status = if item.done { "已完成" } else { "待处理" }
    match item.kind {
      "image" => {
        let dims = if item.width > 0 && item.height > 0 {
          "（\{item.width} × \{item.height}）"
        } else {
          ""
        }
        let img_rel = "images/\{seq}-\{item.id}.\{item.ext}"
        buf.write_string("## \{seq}. 截图\{dims} [\{status}]\n\n")
        buf.write_string("![截图 \{seq}](\{img_rel})\n\n")
      }
      "link" => {
        let label = if item.host.is_empty() { item.text } else { item.host }
        buf.write_string("## \{seq}. 链接 · \{label} [\{status}]\n\n")
        buf.write_string(
          "- 原地址：[\{item.text.trim()}](\{item.text.trim()})\n\n",
        )
      }
      "code" => {
        let fence_lang = if item.lang.is_empty() { "text" } else { item.lang }
        buf.write_string("## \{seq}. 代码（\{fence_lang}） [\{status}]\n\n")
        buf.write_string("```\{fence_lang}\n")
        buf.write_string(item.text)
        if !item.text.has_suffix("\n") {
          buf.write_char('\n')
        }
        buf.write_string("```\n\n")
      }
      _ => {
        buf.write_string("## \{seq}. 文本 [\{status}]\n\n")
        buf.write_string(item.text)
        buf.write_string("\n\n")
      }
    }
  }
  buf.to_string()
}

///|
/// Package inbox items into a verifiable PKWARE `.zip` bundle containing
/// `README.md`, `manifest.json` (with SHA-256 digests), code/text files, and screenshots.
pub fn build_zip_bundle(
  items : Array[BundleItem],
  exported_at_ms~ : Int64 = 0L,
) -> Bytes raise ArchiveError {
  let zip = ZipBuilder::new()
  let md = build_markdown_report(items)
  let md_bytes = @utf8.encode(md)
  zip.add_file("README.md", md_bytes, compression=Auto, mtime_ms=exported_at_ms)

  let manifest_files : Array[Json] = [
    {
      "path": "README.md",
      "bytes": md_bytes.length(),
      "sha256": sha256_hex(md_bytes[:]),
    },
  ]

  for idx in 0..<items.length() {
    let item = items[idx]
    let seq = two_digits(idx + 1)
    if item.kind == "image" {
      if item.image_data is Some(raw) {
        let path = "images/\{seq}-\{item.id}.\{item.ext}"
        // Images are already compressed; store uncompressed to avoid wasted CPU.
        zip.add_file(path, raw, compression=Store, mtime_ms=item.received)
        manifest_files.push({
          "path": path,
          "id": item.id,
          "kind": item.kind,
          "done": item.done,
          "width": item.width,
          "height": item.height,
          "bytes": raw.length(),
          "sha256": sha256_hex(raw[:]),
        })
      }
    } else {
      let ext = if item.kind == "code" {
        lang_file_ext(item.lang)
      } else {
        "txt"
      }
      let path = "items/\{seq}-\{item.kind}.\{ext}"
      let raw = @utf8.encode(item.text)
      zip.add_file(path, raw, compression=Auto, mtime_ms=item.received)
      manifest_files.push({
        "path": path,
        "id": item.id,
        "kind": item.kind,
        "lang": item.lang,
        "host": item.host,
        "done": item.done,
        "bytes": raw.length(),
        "sha256": sha256_hex(raw[:]),
      })
    }
  }

  let manifest : Json = {
    "format": "jiezheyong-bundle",
    "version": 1,
    "exportedAt": exported_at_ms,
    "itemCount": items.length(),
    "files": Json::array(manifest_files),
  }
  zip.add_text(
    "manifest.json",
    manifest.stringify(),
    compression=Auto,
    mtime_ms=exported_at_ms,
  )
  zip.finish()
}
