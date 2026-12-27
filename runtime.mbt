///|
/// Package version string matching `moon.mod`.
pub const Version : String = "0.2.0"

///|
/// Runtime configuration for launching the desktop and phone HTTP servers.
pub struct Config {
  bind_host : String
  data_dir : String
  export_dir : String
  demo : Bool
  desktop_port : Int32
  phone_port : Int32
  show_qr : Bool
}

///|
/// Construct a `Config` explicitly with optional port and terminal QR overrides.
pub fn Config::new(
  bind_host~ : String = "127.0.0.1",
  data_dir~ : String,
  export_dir~ : String,
  demo~ : Bool = false,
  desktop_port~ : Int32 = DefaultDesktopPort,
  phone_port~ : Int32 = DefaultPhonePort,
  show_qr~ : Bool = false,
) -> Config {
  { bind_host, data_dir, export_dir, demo, desktop_port, phone_port, show_qr, }
}

///|
/// Resolve the platform-appropriate default base directory for application data.
///
/// Uses `%LOCALAPPDATA%/Jiezheyong` on Windows, `$XDG_DATA_HOME/jiezheyong` or
/// `$HOME/.local/share/jiezheyong` on Unix-like systems, falling back to `.local/Jiezheyong`.
pub fn default_data_base() -> String {
  match @env.get_env_var("LOCALAPPDATA") {
    Some(dir) if !dir.is_empty() => dir + "/Jiezheyong"
    _ =>
      match @env.get_env_var("XDG_DATA_HOME") {
        Some(dir) if !dir.is_empty() => dir + "/jiezheyong"
        _ =>
          match @env.get_env_var("HOME") {
            Some(home) if !home.is_empty() => home + "/.local/share/jiezheyong"
            _ => ".local/Jiezheyong"
          }
      }
  }
}

///|
/// Load runtime configuration from `JZY_*` environment variables with optional CLI overrides.
pub fn Config::from_env(
  demo_override? : Bool,
  bind_override? : String,
  data_override? : String,
  export_override? : String,
  desktop_port_override? : Int32,
  phone_port_override? : Int32,
  show_qr~ : Bool = false,
) -> Config {
  let demo = match demo_override {
    Some(flag) => flag
    None => @env.get_env_var("JZY_DEMO") == Some("1")
  }
  let bind_host = if demo {
    "127.0.0.1"
  } else {
    match bind_override {
      Some(host) => host
      None => @env.get_env_var("JZY_BIND").unwrap_or("127.0.0.1")
    }
  }
  let base = default_data_base()
  let data_dir = match data_override {
    Some(dir) => dir
    None =>
      if demo {
        base + "/demo/data"
      } else {
        @env.get_env_var("JZY_DATA").unwrap_or(base + "/data")
      }
  }
  let export_dir = match export_override {
    Some(dir) => dir
    None =>
      if demo {
        base + "/demo/saved"
      } else {
        @env.get_env_var("JZY_EXPORT").unwrap_or(base + "/saved")
      }
  }
  {
    bind_host,
    data_dir,
    export_dir,
    demo,
    desktop_port: desktop_port_override.unwrap_or(DefaultDesktopPort),
    phone_port: phone_port_override.unwrap_or(DefaultPhonePort),
    show_qr,
  }
}

///|
/// Start the desktop management and phone upload servers using an explicit `Config`.
pub async fn run_with_config(config : Config) -> Unit {
  let host = if config.demo { "127.0.0.1" } else { config.bind_host }
  guard allow_bind(host) else {
    fail("请指定本机私有 IPv4 地址，或使用 127.0.0.1 试用")
  }
  @fs.mkdir(config.data_dir + "/images", recursive=true, allow_existing=true)
  let lock = @fs.open(
    config.data_dir + "/instance.lock",
    mode=ReadWrite,
    create_mode=OpenOrCreate,
  )
  defer lock.close()
  guard lock.try_lock(Exclusive) else {
    fail("已有实例在使用此收件箱")
  }
  let db = Store::new(config.data_dir, config.export_dir)
  let fresh = config.demo && !@fs.exists(config.data_dir + "/index.json")
  db.load() catch {
    e =>
      fail(
        "无法读取索引，请备份 \{config.data_dir} 后检查 index.json 和 images，原文件已保留。\{e}",
      )
  }
  let server = @http.Server(
    @socket.Addr::parse("127.0.0.1:\{config.desktop_port}"),
    reuse_addr=false,
  )
  defer server.close()
  let desktop = server.local_addr().to_string()
  @async.with_task_group() <| group => {
    let app : App = {
      store: db,
      desktop,
      mobile_host: host,
      mobile_port: config.phone_port,
      mobile: "\{host}:\{config.phone_port}",
      admin: token(24),
      group,
      access: Pairing::new(),
      listener: None,
      seq: 1L,
    }
    if fresh {
      seed_demo(db)
    }
    app.open_phone()
    println("Inbox: http://\{desktop}   Send: http://\{app.mobile}")
    println("PIN:   \{app.access.pin()}")
    if config.show_qr {
      try {
        let qr = @qrcode.encode("http://" + app.mobile)
        println(qr.to_terminal(border=1))
      } catch {
        _ => ()
      }
    }
    println("HTTP / trusted networks only. Press Ctrl+C to stop.")
    app.serve(server, true)
  }
}

///|
/// Start the server using configuration loaded from environment variables.
pub async fn run_inbox() -> Unit {
  run_with_config(Config::from_env())
}
