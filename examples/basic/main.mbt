///|
/// Minimal runnable example demonstrating the `cin330/jiezheyong` library API:
/// classification, durable store persistence, idempotent retry, state changes,
/// and screenshot export.
async fn run_example() -> Unit {
  let root = @fs.tmpdir(prefix="jzy-example")
  defer @fs.remove(root, recursive=true)
  @fs.mkdir(root + "/images", recursive=true, allow_existing=true)
  let store = @jiezheyong.Store::new(root, root + "/saved")
  store.load()

  // 1. Accept three PTA-style items: screenshot, problem link, and C code.
  let img_key = @jiezheyong.token(16)
  let img = store.accept(img_key, "image", @jiezheyong.demo_image())
  let link = store.accept(
    @jiezheyong.token(16),
    "text",
    b"https://pintia.cn/problem-sets/994805342720868352",
  )
  let code_key = @jiezheyong.token(16)
  let snippet = "int main(void) {\n    return 0;\n}\n"
  let code = store.accept(code_key, "code", @utf8.encode(snippet))

  // 2. Retrying with the same request key returns the original item without duplicating.
  let retry = store.accept(code_key, "code", @utf8.encode(snippet))
  guard retry.id == code.id && store.items().length() == 3 else {
    fail("idempotent retry invariant failed")
  }

  // 3. Export screenshot and mark the link done.
  let exported = store.export_image(img)
  let (next, evicted) = @jiezheyong.change(store.items(), link.id, "done")
  store.commit(next, evicted)

  println(
    "Stored \{store.items().length()} items: image(\{img.ext}), link(\{link.host}), code(\{code.size}B)",
  )
  println("Exported screenshot to: \{exported}")
  println("Demo completed cleanly.")
}

///|
async fn main {
  run_example() catch {
    e => println("Example failed: \{e}")
  }
}
