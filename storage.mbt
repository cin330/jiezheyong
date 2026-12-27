///|
/// Serialized local store backed by `index.json` and an `images/` cache directory.
struct Store {
  root : String
  export_dir : String
  mut items : Array[Item]
  lock : @async.Mutex
}

///|
/// Create an unloaded `Store` pointing at data directory `root` and `export_dir`.
pub fn Store::new(root : String, export_dir : String) -> Store {
  { root, export_dir, items: [], lock: @async.Mutex(), }
}

///|
/// Return the store data root path.
pub fn Store::root(self : Store) -> String {
  self.root
}

///|
/// Return the configured screenshot export directory path.
pub fn Store::export_dir(self : Store) -> String {
  self.export_dir
}

///|
/// Return a shallow copy of the current items in receipt order.
pub fn Store::items(self : Store) -> Array[Item] {
  self.items.copy()
}

///|
/// Return the cached image path for an image `item`.
pub fn Store::image_path(self : Store, item : Item) -> String {
  "\{self.root}/images/\{item.id}.\{item.ext}"
}

///|
fn json_str_field(obj : Map[String, Json], key : String) -> String raise {
  match obj.get(key) {
    Some(String(s)) => s
    _ => fail("索引缺少字符串字段 \{key}")
  }
}

///|
fn json_opt_str_field(obj : Map[String, Json], key : String) -> String {
  match obj.get(key) {
    Some(String(s)) => s
    _ => ""
  }
}

///|
fn json_int_field(obj : Map[String, Json], key : String) -> Int32 raise {
  match obj.get(key) {
    Some(Number(n, ..)) => n.to_int()
    _ => fail("索引缺少整数字段 \{key}")
  }
}

///|
fn json_opt_int_field(obj : Map[String, Json], key : String) -> Int32 {
  match obj.get(key) {
    Some(Number(n, ..)) => n.to_int()
    _ => 0
  }
}

///|
fn json_int64_field(obj : Map[String, Json], key : String) -> Int64 raise {
  match obj.get(key) {
    Some(String(raw)) => @string.parse_int64(raw)
    Some(Number(n, repr~)) =>
      match repr {
        Some(raw) => @string.parse_int64(raw) catch { _ => n.to_int64() }
        None => n.to_int64()
      }
    _ => fail("索引缺少时间戳字段 \{key}")
  }
}

///|
fn json_bool_field(obj : Map[String, Json], key : String) -> Bool raise {
  match obj.get(key) {
    Some(True) => true
    Some(False) => false
    _ => fail("索引缺少布尔字段 \{key}")
  }
}

///|
/// Parse both legacy v1 and enriched v2 `index.json` snapshots cleanly.
fn parse_index_json(raw : Json) -> (Int32, Array[Item]) raise {
  guard raw is Object(root) else { fail("索引根节点必须为对象") }
  let version = json_int_field(root, "version")
  guard version == 1 || version == IndexVersion else {
    fail("索引版本不受支持：\{version}")
  }
  guard root.get("items") is Some(Array(arr)) else {
    fail("索引缺少 items 数组")
  }
  guard arr.length() <= Capacity else { fail("索引容量异常") }
  let items : Array[Item] = []
  for entry in arr {
    guard entry is Object(obj) else { fail("索引条目格式异常") }
    items.push({
      id: json_str_field(obj, "id"),
      key: json_str_field(obj, "key"),
      received: json_int64_field(obj, "received"),
      kind: json_str_field(obj, "kind"),
      text: json_str_field(obj, "text"),
      host: json_str_field(obj, "host"),
      ext: json_str_field(obj, "ext"),
      size: json_int_field(obj, "size"),
      done: json_bool_field(obj, "done"),
      width: json_opt_int_field(obj, "width"),
      height: json_opt_int_field(obj, "height"),
      lang: json_opt_str_field(obj, "lang"),
      lines: json_opt_int_field(obj, "lines"),
      sha256: json_opt_str_field(obj, "sha256"),
    })
  }
  (version, items)
}

///|
/// Load and strictly validate `index.json` and cached images from disk.
///
/// Supports both v1 and v2 snapshots (backfilling dimensions, language, and SHA-256
/// for legacy v1 entries). Refuses to start if orphaned temp files, orphaned images,
/// corrupted CRC/structure, or mismatched checksums are detected.
pub async fn Store::load(self : Store) -> Unit {
  let path = self.root + "/index.json"
  if !@fs.exists(path) {
    guard !@fs.exists(path + ".tmp") &&
      @fs.readdir(self.root + "/images").is_empty() else {
      fail("索引缺失，发现待恢复的数据")
    }
    self.commit([], None)
    return
  }
  let raw_json = @json.parse(@fs.read_text(path), reject_duplicate_keys=true)
  let (_ver, parsed) = parse_index_json(raw_json)
  let ids : Map[String, Bool] = Map([])
  let keys : Map[String, Bool] = Map([])
  let validated : Array[Item] = []
  for i in parsed {
    guard valid_id(i.id) &&
      valid_id(i.key) &&
      !ids.contains(i.id) &&
      !keys.contains(i.key) else {
      fail("索引编号异常")
    }
    ids[i.id] = true
    keys[i.key] = true
    if i.kind == "image" {
      let img_path = self.image_path(i)
      guard (i.ext == "png" || i.ext == "jpg") &&
        i.size <= MaxImage &&
        i.text == "" &&
        @fs.file_size(img_path) == i.size.to_int64() else {
        fail("图片与索引不匹配")
      }
      let raw_bytes = @fs.read_binary(img_path)
      let info = inspect_image(raw_bytes)
      guard info.format.ext() == i.ext else {
        fail("图片格式与索引不匹配")
      }
      let digest = @archive.sha256_hex(raw_bytes[:])
      if !i.sha256.is_empty() {
        guard i.sha256 == digest else { fail("图片 SHA-256 校验失败") }
      }
      validated.push({
        ..i,
        width: info.display_width,
        height: info.display_height,
        sha256: digest,
      })
    } else {
      let encoded = @utf8.encode(i.text)
      guard i.ext == "" &&
        i.size <= MaxText &&
        encoded.length() == i.size &&
        !i.text.trim().is_empty() &&
        classify(i.text, i.kind == "code") == (i.kind, i.host) else {
        fail("正文与索引不匹配")
      }
      let digest = @archive.sha256_hex(encoded[:])
      if !i.sha256.is_empty() {
        guard i.sha256 == digest else { fail("正文 SHA-256 校验失败") }
      }
      let lang = if i.kind == "code" {
        if i.lang.is_empty() {
          @highlight.detect_language(i.text).id()
        } else {
          i.lang
        }
      } else {
        ""
      }
      let lines = if i.lines > 0 { i.lines } else { count_lines(i.text) }
      validated.push({ ..i, lang, lines, sha256: digest, })
    }
  }
  self.items = validated
}

///|
/// 只清理由应用创建的缓存。清理失败不能撤销已经持久化的提交。
async fn Store::cleanup(self : Store, old : Item?) -> Unit nocancel {
  if old is Some(item) && item.kind == "image" {
    @fs.remove(self.image_path(item), allow_missing=true) catch {
      _ => println("缓存清理失败，请检查 images 目录")
    }
  }
}

///|
/// Persist `next` atomically via `index.json.tmp`, update the in-memory snapshot,
/// and best-effort clean up any removed image cache `old`.
pub async fn Store::commit(
  self : Store,
  next : Array[Item],
  old : Item?,
) -> Unit {
  let index : Index = { version: IndexVersion, items: next, }
  let path = self.root + "/index.json"
  @fs.write_text(path + ".tmp", @json.to_json(index).stringify(), sync=Full)
  @fs.rename(path + ".tmp", path, replace=true)
  self.items = next
  self.cleanup(old)
}

///|
/// Atomically commit `next` and best-effort clean up multiple removed image caches.
pub async fn Store::commit_many(
  self : Store,
  next : Array[Item],
  removed : Array[Item],
) -> Unit {
  let index : Index = { version: IndexVersion, items: next, }
  let path = self.root + "/index.json"
  @fs.write_text(path + ".tmp", @json.to_json(index).stringify(), sync=Full)
  @fs.rename(path + ".tmp", path, replace=true)
  self.items = next
  for item in removed {
    self.cleanup(Some(item))
  }
}

///|
/// Validate, deduplicate by request `key`, store image bytes if needed, and commit.
pub async fn Store::accept(
  self : Store,
  key : String,
  mode : String,
  data : Bytes,
) -> Item {
  let incoming = make_item(key, mode, data)
  if self.items.iter().find_first(i => i.key == key) is Some(existing) {
    guard incoming.kind == existing.kind &&
      incoming.text == existing.text &&
      (mode != "image" || data == @fs.read_binary(self.image_path(existing))) else {
      raise Reject(409, "请求编号已用于其他内容，请重新编辑")
    }
    return existing
  }
  let (next, evicted) = insert_item(self.items, incoming)
  if mode == "image" {
    save_new(self.image_path(incoming), data)
  }
  errdefer self.cleanup(Some(incoming))
  self.commit(next, evicted)
  incoming
}

///|
/// 拿到独占创建的句柄后才注册清理，写入失败时不会碰到已有文件。
async fn save_new(path : String, data : Bytes) -> Unit {
  let file = @fs.open(path, mode=WriteOnly, create_mode=CreateNew, sync=Full)
  errdefer (@fs.remove(path, allow_missing=true) catch { _ => () })
  defer file.close()
  file.write(data)
}

///|
/// Export a cached image item to `export_dir`, appending ` (n)` to avoid overwrites.
pub async fn Store::export_image(self : Store, item : Item) -> String {
  @fs.mkdir(self.export_dir, allow_existing=true, recursive=true)
  let data = @fs.read_binary(self.image_path(item))
  for n in 0..<10000 {
    let suffix = if n == 0 { "" } else { " (\{n})" }
    let path = "\{self.export_dir}/截图-\{item.received}\{suffix}.\{item.ext}"
    if @fs.exists(path) {
      continue
    }
    save_new(path, data)
    return path
  }
  fail("重名文件过多")
}

///|
/// Build a structured Markdown summary of current inbox items.
pub fn Store::build_markdown(
  self : Store,
  include_done~ : Bool = true,
) -> String {
  let bundle_items : Array[@archive.BundleItem] = []
  for item in self.items {
    if !include_done && item.done {
      continue
    }
    bundle_items.push(
      @archive.BundleItem::new(
        id=item.id,
        kind=item.kind,
        received=item.received,
        done=item.done,
        text=item.text,
        host=item.host,
        lang=item.lang,
        ext=item.ext,
        width=item.width,
        height=item.height,
        image_data=None,
      ),
    )
  }
  @archive.build_markdown_report(bundle_items)
}

///|
/// Package current inbox items (with cached screenshots) into a verifiable `.zip` bundle.
pub async fn Store::build_bundle(
  self : Store,
  include_done~ : Bool = true,
) -> Bytes {
  let bundle_items : Array[@archive.BundleItem] = []
  for item in self.items {
    if !include_done && item.done {
      continue
    }
    let image_data = if item.kind == "image" {
      Some(@fs.read_binary(self.image_path(item)))
    } else {
      None
    }
    bundle_items.push(
      @archive.BundleItem::new(
        id=item.id,
        kind=item.kind,
        received=item.received,
        done=item.done,
        text=item.text,
        host=item.host,
        lang=item.lang,
        ext=item.ext,
        width=item.width,
        height=item.height,
        image_data~,
      ),
    )
  }
  let now = @env.now().reinterpret_as_int64()
  @archive.build_zip_bundle(bundle_items, exported_at_ms=now)
}

///|
/// Export current inbox items as a `.zip` bundle written into `export_dir`.
pub async fn Store::export_bundle(
  self : Store,
  include_done~ : Bool = true,
) -> String {
  @fs.mkdir(self.export_dir, allow_existing=true, recursive=true)
  let zip_bytes = self.build_bundle(include_done~)
  let stamp = @env.now().reinterpret_as_int64()
  for n in 0..<10000 {
    let suffix = if n == 0 { "" } else { " (\{n})" }
    let path = "\{self.export_dir}/接着用归档-\{stamp}\{suffix}.zip"
    if @fs.exists(path) {
      continue
    }
    save_new(path, zip_bytes)
    return path
  }
  fail("重名归档文件过多")
}

///|
/// Verify on-disk index, all cached images, and report any stray files in `images/`.
pub async fn Store::verify_integrity(self : Store) -> Array[String] {
  self.load()
  let report : Array[String] = []
  let referenced : Map[String, Bool] = Map([])
  let mut pending = 0
  let mut images = 0
  for item in self.items {
    if !item.done {
      pending += 1
    }
    if item.kind == "image" {
      images += 1
      referenced["\{item.id}.\{item.ext}"] = true
    }
  }
  report.push(
    "Index OK: \{self.items.length()} items (\{pending} pending, \{self.items.length() - pending} completed, \{images} verified images)",
  )
  let entries = @fs.readdir(self.root + "/images")
  let mut stray = 0
  for entry in entries {
    if !referenced.contains(entry) {
      stray += 1
      report.push("Warning: unreferenced file in images/: \{entry}")
    }
  }
  if stray == 0 {
    report.push("Cache OK: no orphaned files in images/")
  }
  report
}

///|
/// Find an item by server-assigned `id`, raising `Reject(404, ...)` if missing.
pub fn Store::lookup(self : Store, id : String) -> Item raise Problem {
  guard self.items.iter().find_first(i => i.id == id) is Some(i) else {
    raise Reject(404, "记录已移除")
  }
  i
}
