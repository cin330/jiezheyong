///|
fn extract_admin_token(html : String) -> String raise {
  let marker = "<meta name=\"admin\" content=\""
  guard html.find(marker) is Some(pos) else { fail("admin meta tag missing") }
  let start = pos + marker.length()
  let rest = html[start:].to_owned()
  guard rest.find("\"") is Some(end) else { fail("admin token quote missing") }
  rest[:end].to_owned()
}

///|
/// Send an HTTP POST request with explicit `Content-Length` (matching browser `fetch`).
async fn post_fixed(
  url : String,
  body : Bytes,
  headers : Map[@http.CaseInsensitiveString, String],
) -> (@http.ResponseHeader, Bytes) {
  headers["Content-Length"] = body.length().to_string()
  let conn = @http.post_stream(url, headers~)
  defer conn.close()
  if body.length() > 0 {
    conn.write(body)
  }
  let res = conn.end_request()
  let data = conn.read_all()
  (res, data)
}

///|
async test "HTTP dual-endpoint isolation, CRUD, export, rotate and pause/resume" {
  let root = @fs.tmpdir(prefix="jzy-http-test")
  defer @fs.remove(root, recursive=true)
  @fs.mkdir(root + "/images")
  let db = Store::new(root, root + "/saved")
  db.load()
  let server = @http.Server(
    @socket.Addr::parse("127.0.0.1:0"),
    reuse_addr=false,
  )
  defer server.close()
  let desktop = server.local_addr().to_string()
  let desktop_origin = "http://" + desktop
  @async.with_task_group() <| group => {
    let app : App = {
      store: db,
      desktop,
      mobile_host: "127.0.0.1",
      mobile_port: 0,
      mobile: "127.0.0.1:0",
      admin: token(24),
      group,
      access: Pairing::new(),
      listener: None,
    }
    app.open_phone()
    let mobile = app.mobile
    let mobile_origin = "http://" + mobile
    let desktop_task = group.spawn(allow_failure=true, () => {
      app.serve(server, true)
    })
    defer @async.protect_from_cancel(() => {
      if app.listener is Some(phone_task) {
        phone_task.cancel()
        phone_task.wait() catch {
          _ => ()
        }
      }
      desktop_task.cancel()
      desktop_task.wait() catch {
        _ => ()
      }
    })

    // 1. Desktop HTML serves injected admin token and security headers.
    let (home_res, home_body) = @http.get(desktop_origin + "/")
    assert_eq(home_res.code, 200)
    assert_eq(home_res.headers.get("Cache-Control"), Some("no-store"))
    assert_eq(home_res.headers.get("X-Content-Type-Options"), Some("nosniff"))
    assert_eq(home_res.headers.get("Referrer-Policy"), Some("no-referrer"))
    assert_eq(
      home_res.headers.get("Cross-Origin-Resource-Policy"),
      Some("same-origin"),
    )
    let admin = extract_admin_token(home_body.text())
    assert_eq(admin, app.admin)

    // 2. Embedded static assets are served cleanly from memory.
    let (css_res, css_body) = @http.get(desktop_origin + "/style.css")
    assert_eq(css_res.code, 200)
    assert_true(css_body.text().contains(":root"))
    let (send_res, send_body) = @http.get(mobile_origin + "/")
    assert_eq(send_res.code, 200)
    assert_true(send_body.text().contains("id=\"pass\""))

    // 3. Permission isolation: desktop requires X-Admin, phone rejects management endpoints.
    let (unauth_res, _) = @http.get(desktop_origin + "/items")
    assert_eq(unauth_res.code, 403)
    let (phone_items_res, _) = @http.get(mobile_origin + "/items")
    assert_eq(phone_items_res.code, 404)
    let (phone_del_res, _) = post_fixed(mobile_origin + "/delete", b"", {
      "Origin": mobile_origin,
    })
    assert_eq(phone_del_res.code, 404)

    // 4. Desktop reads current PIN; phone enforces Origin, fixed Content-Length (411), and PIN.
    let (list_res, list_body) = @http.get(desktop_origin + "/items", headers={
      "X-Admin": admin,
    })
    assert_eq(list_res.code, 200)
    let pin = match list_body.json() {
      { "pin": String(p), "active": True, .. } => p
      _ => fail("unexpected /items payload")
    }
    let (bad_origin_res, _) = post_fixed(
      mobile_origin + "/session",
      @utf8.encode(pin),
      { "Origin": desktop_origin },
    )
    assert_eq(bad_origin_res.code, 403)
    // Chunked transfer encoding without Content-Length must be rejected with 411.
    let (chunked_res, _) = @http.post_text(mobile_origin + "/session", pin, headers={
      "Origin": mobile_origin,
    })
    assert_eq(chunked_res.code, 411)
    let (bad_pin_res, _) = post_fixed(mobile_origin + "/session", b"999999", {
      "Origin": mobile_origin,
    })
    assert_eq(bad_pin_res.code, 401)
    let (oversized_pin_res, _) = post_fixed(
      mobile_origin + "/session",
      Bytes::make(40, b'1'),
      { "Origin": mobile_origin },
    )
    assert_eq(oversized_pin_res.code, 413)

    // 5. Valid login + upload link, code, and PNG image with idempotent retry & conflict detection.
    let (login_res, login_body) = post_fixed(
      mobile_origin + "/session",
      @utf8.encode(pin),
      { "Origin": mobile_origin },
    )
    assert_eq(login_res.code, 200)
    let session = match @json.parse(@utf8.decode(login_body)) {
      { "session": String(s), .. } => s
      _ => fail("missing session")
    }
    let img_key = token(16)
    let png = minimal_png()
    let (img_res, img_body) = post_fixed(mobile_origin + "/items", png, {
      "Origin": mobile_origin,
      "X-Session": session,
      "X-Kind": "image",
      "X-Request-Id": img_key,
    })
    assert_eq(img_res.code, 200)
    let img_id = match @json.parse(@utf8.decode(img_body)) {
      { "id": String(id), "kind": "image", .. } => id
      _ => fail("unexpected image receipt")
    }
    let (retry_res, retry_body) = post_fixed(mobile_origin + "/items", png, {
      "Origin": mobile_origin,
      "X-Session": session,
      "X-Kind": "image",
      "X-Request-Id": img_key,
    })
    assert_eq(retry_res.code, 200)
    match @json.parse(@utf8.decode(retry_body)) {
      { "id": String(id), .. } => assert_eq(id, img_id)
      _ => fail("unexpected retry receipt")
    }
    let (conflict_res, _) = post_fixed(
      mobile_origin + "/items",
      minimal_jpeg(),
      {
        "Origin": mobile_origin,
        "X-Session": session,
        "X-Kind": "image",
        "X-Request-Id": img_key,
      },
    )
    assert_eq(conflict_res.code, 409)
    let (link_res, link_body) = post_fixed(
      mobile_origin + "/items",
      b"https://pintia.cn/problem-sets/42",
      {
        "Origin": mobile_origin,
        "X-Session": session,
        "X-Kind": "text",
        "X-Request-Id": token(16),
      },
    )
    assert_eq(link_res.code, 200)
    let link_id = match @json.parse(@utf8.decode(link_body)) {
      { "id": String(id), "kind": "link", .. } => id
      _ => fail("unexpected link receipt")
    }

    // 6. Desktop fetches image bytes, exports screenshot, marks done, restores, and deletes.
    let (get_img_res, get_img_body) = @http.get(desktop_origin + "/image", headers={
      "X-Admin": admin,
      "X-Item": img_id,
    })
    assert_eq(get_img_res.code, 200)
    assert_eq(get_img_body.binary(), png)
    let (exp_res, exp_body) = post_fixed(desktop_origin + "/export", b"", {
      "Origin": desktop_origin,
      "X-Admin": admin,
      "X-Item": img_id,
    })
    assert_eq(exp_res.code, 200)
    match @json.parse(@utf8.decode(exp_body)) {
      { "path": String(saved_path), .. } =>
        assert_eq(@fs.read_binary(saved_path), png)
      _ => fail("missing export path")
    }
    let (done_res, _) = post_fixed(desktop_origin + "/done", b"", {
      "Origin": desktop_origin,
      "X-Admin": admin,
      "X-Item": link_id,
    })
    assert_eq(done_res.code, 200)
    let (restore_res, _) = post_fixed(desktop_origin + "/restore", b"", {
      "Origin": desktop_origin,
      "X-Admin": admin,
      "X-Item": link_id,
    })
    assert_eq(restore_res.code, 200)
    let (del_res, _) = post_fixed(desktop_origin + "/delete", b"", {
      "Origin": desktop_origin,
      "X-Admin": admin,
      "X-Item": img_id,
    })
    assert_eq(del_res.code, 200)

    // 7. Rotate invalidates active phone session; pause/resume toggles phone listener.
    let (rot_res, _) = post_fixed(desktop_origin + "/rotate", b"", {
      "Origin": desktop_origin,
      "X-Admin": admin,
    })
    assert_eq(rot_res.code, 200)
    let (stale_res, _) = post_fixed(mobile_origin + "/items", b"stale", {
      "Origin": mobile_origin,
      "X-Session": session,
      "X-Kind": "text",
      "X-Request-Id": token(16),
    })
    assert_eq(stale_res.code, 401)
    let (pause_res, _) = post_fixed(desktop_origin + "/pause", b"", {
      "Origin": desktop_origin,
      "X-Admin": admin,
    })
    assert_eq(pause_res.code, 200)
    let (_, paused_body) = @http.get(desktop_origin + "/items", headers={
      "X-Admin": admin,
    })
    match paused_body.json() {
      { "active": False, "pin": "", .. } => ()
      _ => fail("expected paused state")
    }
    let (resume_res, _) = post_fixed(desktop_origin + "/resume", b"", {
      "Origin": desktop_origin,
      "X-Admin": admin,
    })
    assert_eq(resume_res.code, 200)
    let (_, resumed_body) = @http.get(desktop_origin + "/items", headers={
      "X-Admin": admin,
    })
    match resumed_body.json() {
      { "active": True, "pin": String(new_pin), .. } =>
        assert_eq(new_pin.length(), 6)
      _ => fail("expected resumed state")
    }
  }
}
