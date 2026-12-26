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
/// Load and strictly validate `index.json` and cached images from disk.
///
/// Creates an empty index if the directory is brand new. Refuses to start if
/// orphaned temporary files, orphaned images, or inconsistent entries exist.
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
  let index : Index = @json.from_json(
    @json.parse(@fs.read_text(path), reject_duplicate_keys=true),
  )
  guard index.version == 1 && index.items.length() <= Capacity else {
    fail("索引版本或容量异常")
  }
  let ids : Map[String, Bool] = Map([])
  let keys : Map[String, Bool] = Map([])
  for i in index.items {
    guard valid_id(i.id) &&
      valid_id(i.key) &&
      !ids.contains(i.id) &&
      !keys.contains(i.key) else {
      fail("索引编号异常")
    }
    ids[i.id] = true
    keys[i.key] = true
    if i.kind == "image" {
      guard (i.ext == "png" || i.ext == "jpg") &&
        i.size <= MaxImage &&
        i.text == "" &&
        @fs.file_size(self.image_path(i)) == i.size.to_int64() &&
        image_ext(@fs.read_binary(self.image_path(i))) == i.ext else {
        fail("图片与索引不匹配")
      }
    } else {
      guard i.ext == "" &&
        i.size <= MaxText &&
        @utf8.encode(i.text).length() == i.size &&
        !i.text.trim().is_empty() &&
        classify(i.text, i.kind == "code") == (i.kind, i.host) else {
        fail("正文与索引不匹配")
      }
    }
  }
  self.items = index.items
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
  let index : Index = { version: 1, items: next, }
  let path = self.root + "/index.json"
  @fs.write_text(path + ".tmp", @json.to_json(index).stringify(), sync=Full)
  @fs.rename(path + ".tmp", path, replace=true)
  self.items = next
  self.cleanup(old)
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
/// Find an item by server-assigned `id`, raising `Reject(404, ...)` if missing.
pub fn Store::lookup(self : Store, id : String) -> Item raise Problem {
  guard self.items.iter().find_first(i => i.id == id) is Some(i) else {
    raise Reject(404, "记录已移除")
  }
  i
}
