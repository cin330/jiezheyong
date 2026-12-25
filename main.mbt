///|
async fn run_inbox() -> Unit {
  let demo = @env.get_env_var("JZY_DEMO") == Some("1")
  let host = if demo {
    "127.0.0.1"
  } else {
    @env.get_env_var("JZY_BIND").unwrap_or("127.0.0.1")
  }
  guard allow_bind(host) else {
    fail("请指定本机私有 IPv4 地址，或使用 127.0.0.1 试用")
  }
  let base = @env.get_env_var("LOCALAPPDATA").unwrap_or(".local") +
    "/Jiezheyong"
  let root = if demo {
    base + "/demo/data"
  } else {
    @env.get_env_var("JZY_DATA").unwrap_or(base + "/data")
  }
  let export_dir = if demo {
    base + "/demo/saved"
  } else {
    @env.get_env_var("JZY_EXPORT").unwrap_or(base + "/saved")
  }
  @fs.mkdir(root + "/images", recursive=true, allow_existing=true)
  let lock = @fs.open(
    root + "/instance.lock",
    mode=ReadWrite,
    create_mode=OpenOrCreate,
  )
  defer lock.close()
  guard lock.try_lock(Exclusive) else {
    fail("已有实例在使用此收件箱")
  }
  let db : Store = { root, export_dir, items: [], lock: @async.Mutex(), }
  let fresh = demo && !@fs.exists(root + "/index.json")
  db.load() catch {
    e =>
      fail(
        "无法读取索引，请备份 \{root} 后检查 index.json 和 images，原文件已保留。\{e}",
      )
  }
  let server = @http.Server(@socket.Addr::parse(Desktop), reuse_addr=false)
  defer server.close()
  @async.with_task_group() <| group => {
    let app : App = {
      store: db,
      mobile: host + ":17861",
      admin: token(24),
      group,
      access: pairing(),
      listener: None,
    }
    if fresh {
      seed_demo(db)
    }
    app.open_phone()
    println("Inbox: http://\{Desktop}   Send: http://\{app.mobile}")
    println("HTTP / trusted networks only. Press Ctrl+C to stop.")
    app.serve(server, true)
  }
}

///|
async fn main {
  run_inbox() catch {
    e => {
      println("启动失败 / Startup failed: \{e}")
      @env.exit(1)
    }
  }
}
