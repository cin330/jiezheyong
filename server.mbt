///|
/// Default loopback listen port for the desktop management interface.
pub const DefaultDesktopPort : Int32 = 17860

///|
/// Default LAN/loopback listen port for the phone upload interface.
pub const DefaultPhonePort : Int32 = 17861

///|
priv struct App {
  store : Store
  desktop : String
  mobile_host : String
  mobile_port : Int32
  mut mobile : String
  admin : String
  group : @async.TaskGroup
  mut access : Pairing
  mut listener : @async.Task[Unit]?
  mut seq : Int64
}

///|
priv struct Reply {
  status : Int32
  mime : String
  data : Bytes
  disposition : String
}

///|
fn reply(value : Json, status~ : Int32 = 200) -> Reply {
  {
    status,
    mime: "application/json; charset=utf-8",
    data: @utf8.encode(value.stringify()),
    disposition: "",
  }
}

///|
fn asset(name : String, mime : String) -> Reply raise Problem {
  match web_asset(name) {
    Some(data) => { status: 200, mime, data, disposition: "", }
    None => raise Reject(404, "资源不存在")
  }
}

///|
fn App::bump(self : App) -> Unit {
  self.seq += 1L
}

///|
fn split_path_query(raw : String) -> (String, String) {
  match raw.find("?") {
    Some(pos) => (raw[:pos].to_owned(), raw[pos + 1:].to_owned())
    None => (raw, "")
  }
}

///|
fn query_param(query : String, key : String) -> String? {
  if query.is_empty() {
    return None
  }
  let prefix = key + "="
  for part in query.split("&") {
    let seg = part.to_owned()
    if seg.has_prefix(prefix) {
      return Some(seg[prefix.length():].to_owned())
    }
  }
  None
}

///|
fn item_to_api_json(item : Item) -> Json {
  let base : Map[String, Json] = {
    "id": Json::string(item.id),
    "key": Json::string(item.key),
    "received": Json::number(item.received.to_double()),
    "kind": Json::string(item.kind),
    "text": Json::string(item.text),
    "host": Json::string(item.host),
    "ext": Json::string(item.ext),
    "size": Json::number(item.size.to_double()),
    "done": Json::boolean(item.done),
    "width": Json::number(item.width.to_double()),
    "height": Json::number(item.height.to_double()),
    "lang": Json::string(item.lang),
    "lines": Json::number(item.lines.to_double()),
    "sha256": Json::string(item.sha256),
  }
  if item.kind == "code" {
    let lang = @highlight.Language::parse(item.lang)
    let hl = @highlight.highlight(item.text, language=lang)
    let html_lines = hl.to_html_lines(max_lines=3)
    base["langLabel"] = Json::string(hl.language.label())
    base["previewHtml"] = Json::array(html_lines.map(l => Json::string(l)))
  }
  Json::object(base)
}

///|
/// 每个连接只服务一次。先限制长度，再读取请求体。
async fn read_body(
  req : @http.RequestHeader,
  conn : @http.ServerConnection,
  limit : Int32,
) -> Bytes {
  guard req.headers.get("Content-Length") is Some(length) &&
    req.headers.get("Transfer-Encoding") is None else {
    raise Reject(411, "请使用固定长度的请求")
  }
  let n = @string.parse_int(length) catch {
    _ => raise Reject(400, "长度无效")
  }
  guard n > 0 else { raise Reject(400, "内容为空") }
  if n > limit {
    raise Reject(
      413, "内容过大，文本上限 64 KiB，截图上限 10 MiB",
    )
  }
  @async.with_timeout(30000, () => conn.read_exactly(n))
}

///|
async fn App::phone(
  self : App,
  req : @http.RequestHeader,
  conn : @http.ServerConnection,
) -> Reply {
  let db = self.store
  let (path, _) = split_path_query(req.path)
  match (req.meth, path) {
    (Get, "/") => asset("send.html", "text/html; charset=utf-8")
    (Get, "/send.js") => asset("send.js", "text/javascript; charset=utf-8")
    (Post, "/session") => {
      let raw = read_body(req, conn, 32)
      let pin = @utf8.decode(raw) catch {
        _ => raise Reject(400, "口令无效")
      }
      db.lock.acquire()
      defer db.lock.release()
      let session = self.access.login(pin, @async.now())
      reply({ "session": session })
    }
    (Post, "/items") => {
      let session = req.headers.get("X-Session").unwrap_or("")
      self.access.authorize(session, @async.now())
      let mode = req.headers.get("X-Kind").unwrap_or("")
      let key = req.headers.get("X-Request-Id").unwrap_or("")
      let bytes = read_body(
        req,
        conn,
        if mode == "image" {
          MaxImage
        } else {
          MaxText
        },
      )
      db.lock.acquire()
      defer db.lock.release()
      self.access.authorize(session, @async.now())
      let i = db.accept(key, mode, bytes)
      self.access.expires = @async.now() + 600000L
      self.bump()
      reply({
        "id": i.id,
        "kind": i.kind,
        "received": i.received,
        "width": i.width,
        "height": i.height,
        "lang": i.lang,
      })
    }
    _ => raise Reject(404, "无此入口")
  }
}

///|
async fn App::open_phone(self : App) -> Unit {
  if self.listener is Some(_) {
    return
  }
  self.access = Pairing::new()
  let server = @http.Server(
    @socket.Addr::parse("\{self.mobile_host}:\{self.mobile_port}"),
    reuse_addr=false,
  )
  self.mobile = server.local_addr().to_string()
  self.bump()
  self.listener = Some(
    self.group.spawn(allow_failure=true, () => {
      defer server.close()
      self.serve(server, false)
    }),
  )
}

///|
async fn App::manage(self : App, req : @http.RequestHeader) -> Reply {
  let db = self.store
  let (path, query) = split_path_query(req.path)
  match (req.meth, path) {
    (Get, "/") => {
      let html = match web_asset_text("index.html") {
        Some(text) => text
        None => raise Reject(500, "缺少管理页面资源")
      }
      let page = html.replace_all(old="__ADMIN__", new=self.admin)
      return {
        status: 200,
        mime: "text/html; charset=utf-8",
        data: @utf8.encode(page),
        disposition: "",
      }
    }
    (Get, "/inbox.js") =>
      return asset("inbox.js", "text/javascript; charset=utf-8")
    _ => ()
  }
  let admin_token = match req.headers.get("X-Admin") {
    Some(tok) => tok
    None => query_param(query, "admin").unwrap_or("")
  }
  guard admin_token == self.admin else {
    raise Reject(403, "管理会话失效，请刷新页面")
  }
  if req.meth == Get && path == "/qr.svg" {
    guard self.listener is Some(_) else { raise Reject(404, "接收已暂停") }
    let svg = @qrcode.encode_svg("http://" + self.mobile, border=2) catch {
      _ => raise Reject(500, "二维码生成失败")
    }
    return {
      status: 200,
      mime: "image/svg+xml; charset=utf-8",
      data: @utf8.encode(svg),
      disposition: "",
    }
  }
  if req.meth == Get && path == "/items" {
    let q = query_param(query, "q").unwrap_or("")
    let kind = query_param(query, "kind").unwrap_or("")
    let visible = if q.is_empty() && kind.is_empty() {
      db.items
    } else {
      filter_items(db.items, query=q, kind~)
    }
    return reply({
      "items": Json::array(visible.map(item_to_api_json)),
      "address": "http://" + self.mobile,
      "active": self.listener is Some(_),
      "pin": if self.listener is Some(_) {
        self.access.pin
      } else {
        ""
      },
      "exportDir": db.export_dir,
      "seq": self.seq,
    })
  }
  if req.meth == Get && path == "/markdown" {
    let include_done = query_param(query, "scope").unwrap_or("all") != "pending"
    return reply({ "markdown": db.build_markdown(include_done~) })
  }
  db.lock.acquire()
  defer db.lock.release()
  let id = req.headers.get("X-Item").unwrap_or("")
  match (req.meth, path) {
    (Get, "/image") => {
      let i = db.lookup(id)
      guard i.kind == "image" else { raise Reject(404, "图片不存在") }
      let mime = if i.ext == "png" { "image/png" } else { "image/jpeg" }
      return {
        status: 200,
        mime,
        data: @fs.read_binary(db.image_path(i)),
        disposition: "",
      }
    }
    (Get, "/highlight") => {
      let i = db.lookup(id)
      let lang = @highlight.Language::parse(i.lang)
      let hl = @highlight.highlight(i.text, language=lang)
      return reply({
        "lang": hl.language.id(),
        "langLabel": hl.language.label(),
        "lines": Json::array(hl.to_html_lines().map(l => Json::string(l))),
        "metrics": @json.to_json(hl.metrics),
      })
    }
    (Get, "/bundle.zip") => {
      let include_done = query_param(query, "scope").unwrap_or("all") !=
        "pending"
      let zip_bytes = db.build_bundle(include_done~) catch {
        _ => raise Reject(500, "打包导出失败")
      }
      return {
        status: 200,
        mime: "application/zip",
        data: zip_bytes,
        disposition: "attachment; filename=\"jiezheyong-bundle.zip\"",
      }
    }
    (Post, "/pause") =>
      if self.listener is Some(task) {
        self.listener = None
        self.access.session = ""
        self.bump()
        task.cancel()
        task.wait() catch {
          _ => ()
        }
      }
    (Post, "/resume") => self.open_phone()
    (Post, "/rotate") => {
      self.access = Pairing::new()
      self.bump()
    }
    (Post, "/export") => {
      let item = db.lookup(id)
      guard item.kind == "image" else {
        raise Reject(400, "只支持导出截图")
      }
      let path = db.export_image(item) catch {
        _ =>
          raise Reject(
            500, "保存失败，原图已保留。请在启动配置中更换可写目录",
          )
      }
      return reply({ "path": path })
    }
    (Post, "/export-bundle") => {
      let include_done = query_param(query, "scope").unwrap_or("all") !=
        "pending"
      let saved_path = db.export_bundle(include_done~) catch {
        _ =>
          raise Reject(
            500, "归档保存失败，请检查导出目录写入权限",
          )
      }
      return reply({ "path": saved_path })
    }
    (Post, "/batch-done") => {
      let (next, updated) = mark_all_done(db.items)
      if updated > 0 {
        db.commit(next, None)
        self.bump()
      }
      return reply({ "ok": true, "updated": updated })
    }
    (Post, "/clear-completed") => {
      let (next, removed) = clear_completed(db.items)
      if removed.length() > 0 {
        db.commit_many(next, removed)
        self.bump()
      }
      return reply({ "ok": true, "removed": removed.length() })
    }
    (Post, "/done") | (Post, "/restore") | (Post, "/delete") => {
      let (next, old) = change(db.items, id, path[1:].to_owned())
      db.commit(next, old)
      self.bump()
    }
    _ => raise Reject(404, "无此入口")
  }
  reply({ "ok": true })
}

///|
async fn App::serve_sse(
  self : App,
  req : @http.RequestHeader,
  conn : @http.ServerConnection,
) -> Unit {
  let (_, query) = split_path_query(req.path)
  let admin_token = match req.headers.get("X-Admin") {
    Some(tok) => tok
    None => query_param(query, "admin").unwrap_or("")
  }
  if req.headers.get("Host") != Some(self.desktop) || admin_token != self.admin {
    let body = @utf8.encode(
      ({ "error": "管理会话失效，请刷新页面" } : Json).stringify(),
    )
    conn.send_response(403, "Error", extra_headers={
      "Content-Type": "application/json; charset=utf-8",
      "Content-Length": body.length().to_string(),
      "Connection": "close",
      "Cache-Control": "no-store",
    })
    conn.write(body)
    conn.end_response()
    conn.close()
    return
  }
  conn.send_response(200, "OK", extra_headers={
    "Content-Type": "text/event-stream; charset=utf-8",
    "Cache-Control": "no-store",
    "Connection": "keep-alive",
    "X-Content-Type-Options": "nosniff",
  })
  let once = query_param(query, "once") == Some("1")
  let mut last_seq = self.seq
  conn.write(@utf8.encode("event: sync\ndata: {\"seq\":\{last_seq}}\n\n"))
  conn.flush_partial_data()
  if once {
    conn.end_response()
    conn.close()
    return
  }
  let mut ticks = 0
  while true {
    @async.sleep(150)
    ticks += 1
    if self.seq != last_seq {
      last_seq = self.seq
      conn.write(@utf8.encode("event: sync\ndata: {\"seq\":\{last_seq}}\n\n")) catch {
        _ => break
      }
      conn.flush_partial_data() catch {
        _ => break
      }
      ticks = 0
    } else if ticks >= 100 {
      conn.write(b": keepalive\n\n") catch {
        _ => break
      }
      conn.flush_partial_data() catch {
        _ => break
      }
      ticks = 0
    }
  }
  conn.close()
}

///|
async fn App::route(
  self : App,
  is_admin : Bool,
  req : @http.RequestHeader,
  conn : @http.ServerConnection,
) -> Reply {
  let host = if is_admin { self.desktop } else { self.mobile }
  guard req.headers.get("Host") == Some(host) else {
    raise Reject(403, "地址不匹配")
  }
  if req.meth == Post || req.headers.get("Origin") is Some(_) {
    guard req.headers.get("Origin") == Some("http://" + host) else {
      raise Reject(403, "请从接着用页面操作")
    }
  }
  let (path, _) = split_path_query(req.path)
  match (req.meth, path) {
    (Get, "/style.css") => asset("style.css", "text/css; charset=utf-8")
    (Get, "/icons.js") => asset("icons.js", "text/javascript; charset=utf-8")
    (Get, "/tray.svg") => asset("tray.svg", "image/svg+xml")
    (Get, "/logo.svg") => asset("logo.svg", "image/svg+xml")
    _ => if is_admin { self.manage(req) } else { self.phone(req, conn) }
  }
}

///|
async fn App::serve(self : App, server : @http.Server, is_admin : Bool) -> Unit {
  server.run_forever(allow_failure=true, max_connections=32) <| ((req, conn) => {
    let (path, _) = split_path_query(req.path)
    if is_admin && req.meth == Get && path == "/events" {
      self.serve_sse(req, conn)
      return
    }
    let res = self.route(is_admin, req, conn) catch {
      Reject(status, msg) => reply({ "error": msg }, status~)
      e => {
        println("Request failed: \{e}")
        reply(
          {
            "error": "操作失败，请检查电脑存储空间和文件权限",
          },
          status=500,
        )
      }
    }
    let headers : Map[@http.CaseInsensitiveString, String] = {
      "Content-Type": res.mime,
      "Content-Length": res.data.length().to_string(),
      "Connection": "close",
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
      "Referrer-Policy": "no-referrer",
      "Cross-Origin-Resource-Policy": "same-origin",
      "Content-Security-Policy": "default-src 'self'; img-src 'self' blob:; frame-ancestors 'none'; object-src 'none'; base-uri 'none'; form-action 'none'",
    }
    if !res.disposition.is_empty() {
      headers["Content-Disposition"] = res.disposition
    }
    conn.send_response(
      res.status,
      if res.status == 200 {
        "OK"
      } else {
        "Error"
      },
      extra_headers=headers,
    )
    conn.write(res.data)
    conn.end_response()
    conn.close()
  })
}
