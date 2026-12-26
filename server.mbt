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
}

///|
priv struct Reply {
  status : Int32
  mime : String
  data : Bytes
}

///|
fn reply(value : Json, status~ : Int32 = 200) -> Reply {
  {
    status,
    mime: "application/json; charset=utf-8",
    data: @utf8.encode(value.stringify()),
  }
}

///|
fn asset(name : String, mime : String) -> Reply raise Problem {
  match web_asset(name) {
    Some(data) => { status: 200, mime, data, }
    None => raise Reject(404, "资源不存在")
  }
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
  match (req.meth, req.path) {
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
      reply({ "id": i.id, "kind": i.kind, "received": i.received })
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
  match (req.meth, req.path) {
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
      }
    }
    (Get, "/inbox.js") =>
      return asset("inbox.js", "text/javascript; charset=utf-8")
    _ => ()
  }
  guard req.headers.get("X-Admin") == Some(self.admin) else {
    raise Reject(403, "管理会话失效，请刷新页面")
  }
  if req.meth == Get && req.path == "/items" {
    return reply({
      "items": @json.to_json(db.items),
      "address": "http://" + self.mobile,
      "active": self.listener is Some(_),
      "pin": if self.listener is Some(_) {
        self.access.pin
      } else {
        ""
      },
      "exportDir": db.export_dir,
    })
  }
  db.lock.acquire()
  defer db.lock.release()
  let id = req.headers.get("X-Item").unwrap_or("")
  match (req.meth, req.path) {
    (Get, "/image") => {
      let i = db.lookup(id)
      guard i.kind == "image" else { raise Reject(404, "图片不存在") }
      let mime = if i.ext == "png" { "image/png" } else { "image/jpeg" }
      return { status: 200, mime, data: @fs.read_binary(db.image_path(i)), }
    }
    (Post, "/pause") =>
      if self.listener is Some(task) {
        self.listener = None
        self.access.session = ""
        task.cancel()
        task.wait() catch {
          _ => ()
        }
      }
    (Post, "/resume") => self.open_phone()
    (Post, "/rotate") => self.access = Pairing::new()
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
    (Post, "/done") | (Post, "/restore") | (Post, "/delete") => {
      let (next, old) = change(db.items, id, req.path[1:].to_owned())
      db.commit(next, old)
    }
    _ => raise Reject(404, "无此入口")
  }
  reply({ "ok": true })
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
  match (req.meth, req.path) {
    (Get, "/style.css") => asset("style.css", "text/css; charset=utf-8")
    (Get, "/icons.js") => asset("icons.js", "text/javascript; charset=utf-8")
    (Get, "/tray.svg") => asset("tray.svg", "image/svg+xml")
    (Get, "/logo.svg") => asset("logo.svg", "image/svg+xml")
    _ => if is_admin { self.manage(req) } else { self.phone(req, conn) }
  }
}

///|
async fn App::serve(self : App, server : @http.Server, is_admin : Bool) -> Unit {
  server.run_forever(allow_failure=true, max_connections=16) <| ((req, conn) => {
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
    conn.send_response(
      res.status,
      if res.status == 200 {
        "OK"
      } else {
        "Error"
      },
      extra_headers={
        "Content-Type": res.mime,
        "Content-Length": res.data.length().to_string(),
        "Connection": "close",
        "Cache-Control": "no-store",
        "X-Content-Type-Options": "nosniff",
        "Referrer-Policy": "no-referrer",
        "Cross-Origin-Resource-Policy": "same-origin",
        "Content-Security-Policy": "default-src 'self'; img-src 'self' blob:; frame-ancestors 'none'; object-src 'none'; base-uri 'none'; form-action 'none'",
      },
    )
    conn.write(res.data)
    conn.end_response()
    conn.close()
  })
}
