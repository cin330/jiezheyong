///|
fn minimal_jpeg() -> Bytes {
  // Valid minimal baseline JPEG: SOI + SOF0(16x12, 8-bit, YCbCr) + SOS + scan byte + EOI.
  b"\xff\xd8\xff\xc0\x00\x11\x08\x00\x0c\x00\x10\x03\x01\x11\x00\x02\x11\x01\x03\x11\x01\xff\xda\x00\x0c\x03\x01\x00\x02\x11\x03\x11\x00\x3f\x00\x00\xff\xd9"
}

///|
fn minimal_png() -> Bytes {
  // Real 1x1 RGB PNG with valid CRC-32 checksums on IHDR, IDAT, and IEND.
  b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x02\x00\x00\x00\x90\x77\x53\xde\x00\x00\x00\x0cIDAT\x08\xd7\x63\xf8\xcf\xc0\x00\x00\x03\x01\x01\x00\x18\xdd\x8d\xb0\x00\x00\x00\x00IEND\xae\x42\x60\x82"
}

///|
test "HTTP(S) only, explicit code wins and mixed text is unchanged" {
  assert_eq(classify("https://pintia.cn/problem-sets/42", false).1, "pintia.cn")
  assert_eq(classify("http://localhost:1234/a", false).0, "link")
  assert_eq(
    classify("  HTTPS://Example.COM/path?q=1#top  ", false),
    ("link", "Example.COM"),
  )
  assert_eq(classify("https://pintia.cn/", true).0, "code")
  for
    s in [
      "javascript:alert(1)", "ftp://site", "file:///etc/passwd", "mailto:a@b.com",
      "data:text/plain,hi", "点击 https://pintia.cn", "https://a\nhttps://b", "https://user:pwd@a",
      "https://a\\b", "https://a\tb", "https://",
    ] {
    assert_eq(classify(s, false).0, "text")
  }
}

///|
test "private addresses and loopback only" {
  for
    host in [
      "192.168.1.42", "192.168.0.1", "192.168.255.254", "10.0.0.1", "10.1.1.3", "10.255.255.254",
      "172.16.0.1", "172.31.0.9", "127.0.0.1",
    ] {
    assert_true(allow_bind(host))
  }
  for
    host in [
      "0.0.0.0", "8.8.8.8", "127.0.0.2", "169.254.1.1", "172.15.255.255", "172.32.0.1",
      "192.167.1.1", "10.0.1.256", "10.1.0.01", "localhost", "10.0.1", "10.0.0.1.2",
      "::", "",
    ] {
    assert_false(allow_bind(host))
  }
}

///|
test "valid_id, token and passcode format invariants" {
  for _ in 0..<10 {
    let id = token(16)
    assert_true(valid_id(id))
    let pin = passcode()
    assert_eq(pin.length(), 6)
    assert_true(pin.iter().all(c => c >= '0' && c <= '9'))
  }
  assert_false(valid_id(""))
  assert_false(valid_id("0123456789abcdef0123456789abcde"))
  assert_false(valid_id("0123456789abcdef0123456789abcdef0"))
  assert_false(valid_id("0123456789ABCDEF0123456789abcdef"))
  assert_false(valid_id("0123456789abcdef0123456789abcdeg"))
}

///|
test "login throttle, idle timeout, new session invalidates old one" {
  let p = Pairing::new()
  for n in 1..<=5 {
    try {
      ignore(p.login("", 0L))
      fail("bad password accepted")
    } catch {
      Reject(status, _) as err => {
        assert_eq(status, if n == 5 { 429 } else { 401 })
        assert_eq(err.status(), status)
        assert_true(!err.message().is_empty())
      }
      e => raise e
    }
  }
  assert_true((Some(p.login(p.pin, 59999L)) catch { _ => None }) is None)
  let t = p.login(p.pin, 60000L)
  p.authorize(t, 659999L)
  assert_true((Some(p.authorize(t, 660000L)) catch { _ => None }) is None)
  assert_true((Some(p.authorize("", 659999L)) catch { _ => None }) is None)
  ignore(p.login(p.pin, 670000L))
  assert_true((Some(p.authorize(t, 670000L)) catch { _ => None }) is None)
}

///|
test "exact UTF-8 size limit, empty input, enriched metadata and bad inputs" {
  let code = "#include <stdio.h>\nint main(void) {\n  // 中文\n\tprintf(\"hi\");\n  return 0;\n}\n"
  let item = make_item(token(16), "code", @utf8.encode(code))
  assert_eq(item.text, code)
  assert_eq(item.lang, "c")
  assert_eq(item.lines, 7)
  assert_eq(item.sha256.length(), 64)

  let img = make_item(token(16), "image", demo_image())
  assert_eq(img.ext, "png")
  assert_eq(img.width, 580)
  assert_eq(img.height, 230)
  assert_eq(img.sha256.length(), 64)

  let key = token(16)
  assert_eq(make_item(key, "text", Bytes::make(MaxText, b'a')).size, MaxText)
  assert_true(
    (Some(make_item(key, "text", Bytes::make(MaxText + 1, b'a'))) catch {
      _ => None
    })
    is None,
  )
  assert_true(
    (Some(make_item(key, "text", b" \n")) catch { _ => None }) is None,
  )
  assert_true(
    (Some(make_item(key, "image", b"not an image")) catch { _ => None }) is None,
  )
  assert_true(
    (Some(make_item("../abc", "code", b"42")) catch { _ => None }) is None,
  )
  assert_true(
    (Some(make_item(key, "text", b"\xff")) catch { _ => None }) is None,
  )
  assert_true(
    (Some(make_item(key, "link", b"https://pintia.cn")) catch { _ => None })
    is None,
  )
}

///|
test "image structural validation for PNG, JPEG and boundary rejections" {
  assert_eq(image_ext(minimal_png()), "png")
  assert_eq(image_ext(demo_image()), "png")
  assert_eq(image_ext(minimal_jpeg()), "jpg")
  let info = inspect_image(minimal_jpeg())
  assert_eq(info.width, 16)
  assert_eq(info.height, 12)
  let bad_png_crc = b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x02\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00IEND\xaeB\x60\x82"
  let bad_jpg_tail = b"\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\xff\x00"
  let short_jpg = b"\xff\xd8\xff\xff\xd9"
  for sample in [b"", bad_png_crc, bad_jpg_tail, short_jpg] {
    try {
      ignore(image_ext(sample))
      fail("invalid image accepted")
    } catch {
      Reject(code, _) => assert_eq(code, 415)
      e => raise e
    }
  }
  try {
    ignore(image_ext(Bytes::make(MaxImage + 1, b'\x00')))
    fail("oversized image accepted")
  } catch {
    Reject(code, _) => assert_eq(code, 413)
    e => raise e
  }
}

///|
test "evict first completed by receipt, batch_done, clear_completed, and filter_items" {
  let items = [ for _ in 0..<Capacity => make_item(token(16), "text", b"data") ]
  let extra = make_item(
    token(16),
    "code",
    b"#include <stdio.h>\nint main(){return 0;}",
  )
  assert_true((Some(insert_item(items, extra)) catch { _ => None }) is None)
  let (later, _) = change(items, items[10].id, "done")
  let (both, _) = change(later, items[1].id, "done")
  let (next, removed) = insert_item(both, extra)
  assert_true(removed == Some(both[1]))
  assert_eq(next.length(), 20)
  assert_eq(next[0].id, items[0].id)
  let (restored, _) = change(next, items[10].id, "restore")
  assert_true(restored.iter().all(i => !i.done))

  // Search filtering by query, kind, and done status.
  assert_eq(filter_items(restored, query="stdio").length(), 1)
  assert_eq(filter_items(restored, kind="code").length(), 1)
  let (all_done, changed) = mark_all_done(restored)
  assert_eq(changed, 20)
  assert_eq(filter_items(all_done, done=true).length(), 20)
  let (kept, cleared) = clear_completed(all_done)
  assert_eq(kept.length(), 0)
  assert_eq(cleared.length(), 20)

  try {
    ignore(change(restored, items[0].id, "unknown"))
    fail("invalid action accepted")
  } catch {
    Reject(code, _) => assert_eq(code, 400)
    e => raise e
  }
  try {
    ignore(change(restored, "00000000000000000000000000000000", "done"))
    fail("missing id accepted")
  } catch {
    Reject(code, _) => assert_eq(code, 404)
    e => raise e
  }
}

///|
test "embedded web assets and demo image are complete" {
  for
    name in [
      "index.html", "send.html", "inbox.js", "send.js", "icons.js", "style.css",
      "logo.svg", "tray.svg",
    ] {
    guard web_asset(name) is Some(bytes) else { fail("missing asset: \{name}") }
    assert_true(bytes.length() > 100)
  }
  assert_true(web_asset("missing.txt") is None)
  assert_true(web_asset("../index.html") is None)
  guard web_asset_text("index.html") is Some(html) else {
    fail("missing index")
  }
  assert_true(html.contains("__ADMIN__"))
  assert_true(html.contains("id=\"qr\""))
  assert_true(html.contains("id=\"exportZip\""))
  guard web_asset_text("send.html") is Some(send_html) else {
    fail("missing send")
  }
  assert_true(send_html.contains("id=\"pass\""))
  assert_eq(image_ext(demo_image()), "png")
}

///|
test "config defaults and overrides" {
  assert_true(!default_data_base().is_empty())
  let demo_cfg = Config::from_env(demo_override=true, bind_override="10.0.0.2")
  assert_true(demo_cfg.demo)
  assert_eq(demo_cfg.bind_host, "127.0.0.1")
  assert_true(demo_cfg.data_dir.has_suffix("/demo/data"))
  assert_true(demo_cfg.export_dir.has_suffix("/demo/saved"))
  let lan_cfg = Config::from_env(
    demo_override=false,
    bind_override="192.168.1.9",
    show_qr=true,
  )
  assert_false(lan_cfg.demo)
  assert_eq(lan_cfg.bind_host, "192.168.1.9")
  assert_true(lan_cfg.show_qr)
}

///|
async test "durable retry, restart, legacy v1 upgrade and failed writes keep previous snapshot" {
  let root = @fs.tmpdir(prefix="jzy-test")
  defer @fs.remove(root, recursive=true)
  @fs.mkdir(root + "/images")
  let db = Store::new(root, root + "/saved")
  db.load()
  let key = token(16)
  let item = db.accept(key, "code", b"\tfoo\n")
  let reopened = Store::new(root, root + "/saved")
  reopened.load()
  assert_eq(reopened.accept(key, "code", b"\tfoo\n").id, item.id)
  assert_true(
    (Some(reopened.accept(key, "code", b"changed")) catch { _ => None }) is None,
  )
  @fs.mkdir(root + "/index.json.tmp")
  assert_true(
    (Some(reopened.accept(token(16), "text", b"new")) catch { _ => None })
    is None,
  )
  assert_eq(reopened.items.length(), 1)
  db.load()
  assert_eq(db.items.length(), 1)
  // Legacy v1 index.json (without width/height/lang/lines/sha256) upgrades seamlessly.
  let v1_root = root + "/v1"
  @fs.mkdir(v1_root + "/images", recursive=true)
  let v1_json =
    #|{"version":1,"items":[{"id":"0123456789abcdef0123456789abcdef","key":"abcdef0123456789abcdef0123456789","received":1766700000000,"kind":"code","text":"#include <stdio.h>\nint main(void){return 0;}","host":"","ext":"","size":44,"done":false}]}
  @fs.write_text(v1_root + "/index.json", v1_json)
  let v1_db = Store::new(v1_root, v1_root + "/saved")
  v1_db.load()
  assert_eq(v1_db.items().length(), 1)
  assert_eq(v1_db.items()[0].lang, "c")
  assert_eq(v1_db.items()[0].lines, 2)
  assert_eq(v1_db.items()[0].sha256.length(), 64)

  // Corrupted index.json is rejected untouched.
  @fs.write_text(root + "/index.json", "bad")
  assert_true((Some(db.load()) catch { _ => None }) is None)
  assert_eq(@fs.read_text(root + "/index.json"), "bad")
}

///|
async test "image storage, duplicate export, ZIP bundle, verify_integrity and orphan rejection" {
  let root = @fs.tmpdir(prefix="jzy-img-test")
  defer @fs.remove(root, recursive=true)
  @fs.mkdir(root + "/images")
  let db = Store::new(root, root + "/saved")
  db.load()
  let key = token(16)
  let png = minimal_png()
  let saved = db.accept(key, "image", png)
  assert_eq(saved.ext, "png")
  assert_eq(saved.width, 1)
  assert_eq(saved.height, 1)
  assert_true(@fs.exists(db.image_path(saved)))
  // Idempotent retry with identical bytes returns original item.
  assert_eq(db.accept(key, "image", png).id, saved.id)
  // Same key with different image bytes raises 409 conflict.
  try {
    ignore(db.accept(key, "image", minimal_jpeg()))
    fail("conflicting image key accepted")
  } catch {
    Reject(code, _) => assert_eq(code, 409)
    e => raise e
  }
  // Exporting the same screenshot twice numbers the second file without overwriting.
  let p1 = db.export_image(saved)
  let p2 = db.export_image(saved)
  assert_true(p1 != p2)
  assert_true(p2.contains(" (1).png"))
  assert_eq(@fs.read_binary(p1), png)
  assert_eq(@fs.read_binary(p2), png)

  // Bundle export creates a verifiable ZIP archive containing README.md, image, and manifest.json.
  let zip_path = db.export_bundle()
  let entries = @archive.read_zip(@fs.read_binary(zip_path))
  assert_eq(entries.length(), 3)
  assert_eq(entries[0].name, "README.md")
  assert_true(entries[1].name.has_prefix("images/01-"))
  assert_eq(entries[1].data, png)
  assert_eq(entries[2].name, "manifest.json")

  // Integrity check succeeds cleanly and reports any stray image file.
  let ok_report = db.verify_integrity()
  assert_true(ok_report.iter().any(l => l.contains("Cache OK")))
  @fs.write_binary(root + "/images/stray.png", png)
  let warn_report = db.verify_integrity()
  assert_true(warn_report.iter().any(l => l.contains("stray.png")))
  @fs.remove(root + "/images/stray.png")

  // Deleting the inbox entry cleans cache while leaving exported files intact.
  let (next, removed) = change(db.items(), saved.id, "delete")
  db.commit(next, removed)
  assert_false(@fs.exists(db.image_path(saved)))
  assert_true(@fs.exists(p1))
  assert_true(@fs.exists(p2))

  // Fresh directory containing an orphaned image without index.json must be rejected.
  let orphan_root = root + "/orphan"
  @fs.mkdir(orphan_root + "/images", recursive=true)
  @fs.write_binary(orphan_root + "/images/stray.png", png)
  let bad_db = Store::new(orphan_root, orphan_root + "/saved")
  assert_true((Some(bad_db.load()) catch { _ => None }) is None)
}

///|
async test "seed_demo populates three expected PTA items with enriched metadata" {
  let root = @fs.tmpdir(prefix="jzy-demo-test")
  defer @fs.remove(root, recursive=true)
  @fs.mkdir(root + "/images")
  let db = Store::new(root, root + "/saved")
  db.load()
  seed_demo(db)
  let items = db.items()
  assert_eq(items.length(), 3)
  assert_eq(items[0].kind, "image")
  assert_eq(items[0].ext, "png")
  assert_eq(items[0].width, 580)
  assert_eq(items[0].height, 230)
  assert_eq(items[1].kind, "link")
  assert_eq(items[1].host, "pintia.cn")
  assert_eq(items[2].kind, "code")
  assert_eq(items[2].lang, "c")
  assert_true(items[2].text.contains("#include <stdio.h>"))
}
