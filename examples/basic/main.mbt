///|
/// Minimal runnable example demonstrating the `cin330/jiezheyong` library and
/// its reusable subpackages: `imgcheck`, `highlight`, `qrcode`, and `archive`.
async fn run_example() -> Unit {
  let root = @fs.tmpdir(prefix="jzy-example")
  defer @fs.remove(root, recursive=true)
  @fs.mkdir(root + "/images", recursive=true, allow_existing=true)
  let store = @jiezheyong.Store::new(root, root + "/saved")
  store.load()

  // 1. Accept three PTA-style items: verified PNG screenshot, link, and C code.
  let img = store.accept(
    @jiezheyong.token(16),
    "image",
    @jiezheyong.demo_image(),
  )
  let link = store.accept(
    @jiezheyong.token(16),
    "text",
    b"https://pintia.cn/problem-sets/994805342720868352",
  )
  let code_key = @jiezheyong.token(16)
  let snippet = "#include <stdio.h>\nint main(void) {\n    printf(\"ok\\n\");\n    return 0;\n}\n"
  let code = store.accept(code_key, "code", @utf8.encode(snippet))

  // 2. Retrying with the same request key is idempotent.
  let retry = store.accept(code_key, "code", @utf8.encode(snippet))
  guard retry.id == code.id && store.items().length() == 3 else {
    fail("idempotent retry invariant failed")
  }

  // 3. Highlight code, generate a verified QR SVG, and package a verifiable ZIP bundle.
  let hl = @highlight.highlight(snippet)
  let qr = @qrcode.encode("http://192.168.1.42:17861/")
  qr.verify()
  let zip_bytes = store.build_bundle()
  let entries = @archive.read_zip(zip_bytes)

  println(
    "Stored \{store.items().length()} items: image(\{img.ext} \{img.width}x\{img.height}), link(\{link.host}), code(\{hl.language.label()} \{code.lines} lines)",
  )
  println(
    "QR: V\{qr.version()} (\{qr.size()}x\{qr.size()}, mask=\{qr.mask()}, svg=\{qr.to_svg().length()}B)",
  )
  println(
    "ZIP bundle: \{zip_bytes.length()}B, \{entries.length()} verified files (SHA-256=\{@archive.sha256_hex(zip_bytes[:])[:12].to_owned()}...)",
  )
  println("Demo completed cleanly.")
}

///|
async fn main {
  run_example() catch {
    e => println("Example failed: \{e}")
  }
}
