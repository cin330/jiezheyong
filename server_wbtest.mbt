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
async test "HTTP dual-endpoint isolation, QR, SSE, highlight, ZIP bundle, CRUD, rotate and pause/resume" {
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
      seq: 1L,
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

    // 2. Live QR SVG and SSE endpoint enforce admin authentication.
    let (qr_unauth, _) = @http.get(desktop_origin + "/qr.svg")
    assert_eq(qr_unauth.code, 403)
    let (qr_res, qr_body) = @http.get(desktop_origin + "/qr.svg?admin=" + admin)
    assert_eq(qr_res.code, 200)
    assert_true(qr_body.text().has_prefix("<svg "))
    let (sse_unauth, _) = @http.get(desktop_origin + "/events?once=1")
    assert_eq(sse_unauth.code, 403)
    let (sse_res, sse_body) = @http.get(
      desktop_origin + "/events?once=1&admin=" + admin,
    )
    assert_eq(sse_res.code, 200)
    assert_true(sse_body.text().contains("event: sync"))

    // 3. Embedded static assets are served cleanly from memory.
    let (css_res, css_body) = @http.get(desktop_origin + "/style.css")
    assert_eq(css_res.code, 200)
    assert_true(css_body.text().contains(":root"))
    let (send_res, send_body) = @http.get(mobile_origin + "/")
    assert_eq(send_res.code, 200)
    assert_true(send_body.text().contains("id=\"pass\""))

    // 4. Permission isolation: desktop requires X-Admin, phone rejects management endpoints.
    let (unauth_res, _) = @http.get(desktop_origin + "/items")
    assert_eq(unauth_res.code, 403)
    let (phone_items_res, _) = @http.get(mobile_origin + "/items")
    assert_eq(phone_items_res.code, 404)
    let (phone_del_res, _) = post_fixed(mobile_origin + "/delete", b"", {
      "Origin": mobile_origin,
    })
    assert_eq(phone_del_res.code, 404)

    // 5. Desktop reads current PIN; phone enforces Origin, fixed Content-Length (411), and PIN.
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

    // 6. Valid login + upload PNG image, link, and C code with idempotent retry & conflict detection.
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
      { "id": String(id), "kind": "image", "width": Number(1, ..), .. } => id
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
    let c_code = b"#include <stdio.h>\nint main(void) { return 0; }\n"
    let (code_res, code_body) = post_fixed(mobile_origin + "/items", c_code, {
      "Origin": mobile_origin,
      "X-Session": session,
      "X-Kind": "code",
      "X-Request-Id": token(16),
    })
    assert_eq(code_res.code, 200)
    let code_id = match @json.parse(@utf8.decode(code_body)) {
      { "id": String(id), "kind": "code", "lang": "c", .. } => id
      _ => fail("unexpected code receipt")
    }

    // 7. Highlight endpoint, query filter, Markdown export, and downloadable/saved ZIP bundle.
    let (hl_res, hl_body) = @http.get(desktop_origin + "/highlight", headers={
      "X-Admin": admin,
      "X-Item": code_id,
    })
    assert_eq(hl_res.code, 200)
    assert_true(hl_body.text().contains("preproc"))
    let (q_res, q_body) = @http.get(desktop_origin + "/items?q=pintia", headers={
      "X-Admin": admin,
    })
    assert_eq(q_res.code, 200)
    match q_body.json() {
      { "items": Array(filtered), .. } => assert_eq(filtered.length(), 1)
      _ => fail("unexpected filtered /items")
    }
    let (md_res, md_body) = @http.get(desktop_origin + "/markdown", headers={
      "X-Admin": admin,
    })
    assert_eq(md_res.code, 200)
    assert_true(md_body.text().contains("pintia.cn"))

    let (zip_res, zip_body) = @http.get(desktop_origin + "/bundle.zip", headers={
      "X-Admin": admin,
    })
    assert_eq(zip_res.code, 200)
    assert_eq(zip_res.headers.get("Content-Type"), Some("application/zip"))
    let zip_entries = @archive.read_zip(zip_body.binary())
    assert_eq(zip_entries.length(), 5)

    let (exp_bundle_res, exp_bundle_body) = post_fixed(
      desktop_origin + "/export-bundle",
      b"",
      { "Origin": desktop_origin, "X-Admin": admin },
    )
    assert_eq(exp_bundle_res.code, 200)
    match @json.parse(@utf8.decode(exp_bundle_body)) {
      { "path": String(saved_zip), .. } =>
        assert_eq(@archive.read_zip(@fs.read_binary(saved_zip)).length(), 5)
      _ => fail("missing exported bundle path")
    }

    // 8. Desktop fetches image bytes, exports screenshot, marks done/restore/delete, batch-done, clear-completed.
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
    let (batch_res, batch_body) = post_fixed(
      desktop_origin + "/batch-done",
      b"",
      { "Origin": desktop_origin, "X-Admin": admin },
    )
    assert_eq(batch_res.code, 200)
    match @json.parse(@utf8.decode(batch_body)) {
      { "updated": Number(3, ..), .. } => ()
      _ => fail("expected 3 updated items")
    }
    let (clear_res, clear_body) = post_fixed(
      desktop_origin + "/clear-completed",
      b"",
      { "Origin": desktop_origin, "X-Admin": admin },
    )
    assert_eq(clear_res.code, 200)
    match @json.parse(@utf8.decode(clear_body)) {
      { "removed": Number(3, ..), .. } => ()
      _ => fail("expected 3 cleared items")
    }

    // 9. Rotate invalidates active phone session; pause/resume toggles phone listener & QR availability.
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
    let (qr_paused, _) = @http.get(desktop_origin + "/qr.svg?admin=" + admin)
    assert_eq(qr_paused.code, 404)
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
