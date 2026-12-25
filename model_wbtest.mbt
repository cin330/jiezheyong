///|
test "HTTP(S) only, explicit code wins and mixed text is unchanged" {
  assert_eq(classify("https://pintia.cn/problem-sets/42", false).1, "pintia.cn")
  assert_eq(classify("http://localhost:1234/a", false).0, "link")
  assert_eq(classify("https://pintia.cn/", true).0, "code")
  for
    s in [
      "javascript:alert(1)", "ftp://site", "点击 https://pintia.cn", "https://a\nhttps://b",
      "https://user:pwd@a", "https://",
    ] {
    assert_eq(classify(s, false).0, "text")
  }
}

///|
test "private addresses and loopback only" {
  for host in ["192.168.1.42", "10.1.1.3", "172.31.0.9", "127.0.0.1"] {
    assert_true(allow_bind(host))
  }
  for
    host in [
      "0.0.0.0", "8.8.8.8", "172.32.0.1", "10.0.1.256", "10.1.0.01", "::",
    ] {
    assert_false(allow_bind(host))
  }
}

///|
test "login throttle, idle timeout, new session invalidates old one" {
  let p = pairing()
  for n in 1..<=5 {
    try {
      ignore(p.login("", 0L))
      fail("bad password accepted")
    } catch {
      Reject(status, _) => assert_eq(status, if n == 5 { 429 } else { 401 })
      e => raise e
    }
  }
  assert_true((Some(p.login(p.pin, 59999L)) catch { _ => None }) is None)
  let t = p.login(p.pin, 60000L)
  p.authorize(t, 659999L)
  assert_true((Some(p.authorize(t, 660000L)) catch { _ => None }) is None)
  ignore(p.login(p.pin, 670000L))
  assert_true((Some(p.authorize(t, 670000L)) catch { _ => None }) is None)
}

///|
test "exact UTF-8 size limit, empty input, bad signature and bad id" {
  let code = "  // 中文\n\tint n=1;\n\n  return n;\n"
  let item = make_item(token(16), "code", @utf8.encode(code))
  assert_eq(item.text, code)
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
}

///|
test "evict first completed by receipt, never a pending item" {
  let items = [ for _ in 0..<Capacity => make_item(token(16), "text", b"data") ]
  let extra = make_item(token(16), "code", b"code")
  assert_true((Some(insert_item(items, extra)) catch { _ => None }) is None)
  let (later, _) = change(items, items[10].id, "done")
  let (both, _) = change(later, items[1].id, "done")
  let (next, removed) = insert_item(both, extra)
  assert_true(removed == Some(both[1]))
  assert_eq(next.length(), 20)
  assert_eq(next[0].id, items[0].id)
  let (restored, _) = change(next, items[10].id, "restore")
  assert_true(restored.iter().all(i => !i.done))
}

///|
async test "durable retry, restart and failed writes keep previous snapshot" {
  let root = @fs.tmpdir(prefix="jzy-test")
  defer @fs.remove(root, recursive=true)
  @fs.mkdir(root + "/images")
  let db : Store = {
    root,
    export_dir: root + "/saved",
    items: [],
    lock: @async.Mutex(),
  }
  db.load()
  let key = token(16)
  let item = db.accept(key, "code", b"\tfoo\n")
  let reopened : Store = { ..db, items: [], }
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
  @fs.write_text(root + "/index.json", "bad")
  assert_true((Some(db.load()) catch { _ => None }) is None)
  assert_eq(@fs.read_text(root + "/index.json"), "bad")
}
