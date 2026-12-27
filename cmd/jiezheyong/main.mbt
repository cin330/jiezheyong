///|
fn print_help() -> Unit {
  let help =
    #|接着用 (jiezheyong) - Phone-to-desktop LAN inbox & toolkit
    #|
    #|Usage:
    #|  jiezheyong [serve] [--demo] [--bind <private-ipv4>] [--port <n>] [--phone-port <n>] [--qr]
    #|  jiezheyong list [--demo] [--data <dir>] [--pending | --completed | --all] [--search <q>] [--json]
    #|  jiezheyong export <out.zip> [--demo] [--data <dir>] [--pending]
    #|  jiezheyong inspect <file>
    #|  jiezheyong qr <text> [--svg <out.svg>] [--ec L|M|Q|H]
    #|  jiezheyong verify [--demo] [--data <dir>]
    #|  jiezheyong doctor [--demo] [--data <dir>] [--export <dir>]
    #|  jiezheyong --version | -v
    #|  jiezheyong --help | -h
    #|
    #|Environment variables:
    #|  JZY_BIND       Phone listen IPv4 address (default: 127.0.0.1, port 17861)
    #|  JZY_DATA       Data directory for index.json and cached images
    #|  JZY_EXPORT     Export directory for saved screenshots and ZIP bundles
    #|  JZY_DEMO       Set to 1 to force isolated loopback demo mode
  println(help)
}

///|
fn require_arg(
  args : Array[String],
  idx : Int32,
  flag : String,
) -> String raise {
  guard idx < args.length() else {
    fail("缺少 \{flag} 参数值。运行 --help 查看用法。")
  }
  args[idx]
}

///|
fn parse_port(raw : String, flag : String) -> Int32 raise {
  let n = @string.parse_int(raw) catch {
    _ => fail("\{flag} 端口无效：\{raw}")
  }
  guard n >= 1 && n <= 65535 else {
    fail("\{flag} 端口需在 1..65535 之间")
  }
  n
}

///|
async fn cmd_serve(args : Array[String], start : Int32) -> Unit {
  let mut demo_override : Bool? = None
  let mut bind_override : String? = None
  let mut data_override : String? = None
  let mut export_override : String? = None
  let mut desktop_port : Int32? = None
  let mut phone_port : Int32? = None
  let mut show_qr = false
  let mut i = start
  while i < args.length() {
    match args[i] {
      "-h" | "--help" => {
        print_help()
        return
      }
      "-v" | "--version" => {
        println("jiezheyong \{@inbox.Version}")
        return
      }
      "--demo" => demo_override = Some(true)
      "--qr" => show_qr = true
      "--bind" => {
        i += 1
        bind_override = Some(require_arg(args, i, "--bind"))
      }
      "--data" => {
        i += 1
        data_override = Some(require_arg(args, i, "--data"))
      }
      "--export" => {
        i += 1
        export_override = Some(require_arg(args, i, "--export"))
      }
      "--port" => {
        i += 1
        desktop_port = Some(
          parse_port(require_arg(args, i, "--port"), "--port"),
        )
      }
      "--phone-port" => {
        i += 1
        phone_port = Some(
          parse_port(require_arg(args, i, "--phone-port"), "--phone-port"),
        )
      }
      other => fail("未知参数: \{other}。运行 --help 查看用法。")
    }
    i += 1
  }
  let config = @inbox.Config::from_env(
    demo_override?,
    bind_override?,
    data_override?,
    export_override?,
    desktop_port_override?=desktop_port,
    phone_port_override?=phone_port,
    show_qr~,
  )
  @inbox.run_with_config(config)
}

///|
async fn cmd_list(args : Array[String], start : Int32) -> Unit {
  let mut demo_override : Bool? = None
  let mut data_override : String? = None
  let mut done_filter : Bool? = None
  let mut query = ""
  let mut as_json = false
  let mut i = start
  while i < args.length() {
    match args[i] {
      "--demo" => demo_override = Some(true)
      "--data" => {
        i += 1
        data_override = Some(require_arg(args, i, "--data"))
      }
      "--pending" => done_filter = Some(false)
      "--completed" => done_filter = Some(true)
      "--all" => done_filter = None
      "--search" => {
        i += 1
        query = require_arg(args, i, "--search")
      }
      "--json" => as_json = true
      other => fail("未知参数: \{other}")
    }
    i += 1
  }
  let cfg = @inbox.Config::from_env(demo_override?, data_override?)
  guard @fs.exists(cfg.data_dir + "/index.json") else {
    if as_json {
      println("[]")
    } else {
      println("收件箱为空（数据目录：\{cfg.data_dir}）")
    }
    return
  }
  let store = @inbox.Store::new(cfg.data_dir, cfg.export_dir)
  store.load()
  let shown = @inbox.filter_items(store.items(), query~, done?=done_filter)
  if as_json {
    println(@json.to_json(shown).stringify())
    return
  }
  if shown.is_empty() {
    println("没有匹配的记录。")
    return
  }
  for idx in 0..<shown.length() {
    let item = shown[idx]
    let badge = if item.done { "[已完成]" } else { "[待处理]" }
    let short_id = item.id[:8].to_owned()
    match item.kind {
      "image" =>
        println(
          "\{idx + 1}. \{badge} IMAGE  \{item.ext.to_upper()} \{item.width}x\{item.height} (\{item.size} B)  id=\{short_id}",
        )
      "link" =>
        println(
          "\{idx + 1}. \{badge} LINK   \{item.host} -> \{item.text.trim()}  id=\{short_id}",
        )
      "code" => {
        let lang = @highlight.Language::parse(item.lang)
        println(
          "\{idx + 1}. \{badge} CODE   \{lang.label()} (\{item.lines} 行, \{item.size} B)  id=\{short_id}",
        )
        let hl = @highlight.highlight(item.text, language=lang)
        println(hl.to_ansi(max_lines=3))
      }
      _ => {
        let first = match item.text.find("\n") {
          Some(p) => item.text[:p].to_owned()
          None => item.text
        }
        println("\{idx + 1}. \{badge} TEXT   \{first}  id=\{short_id}")
      }
    }
  }
}

///|
async fn cmd_export(args : Array[String], start : Int32) -> Unit {
  let mut out_path = ""
  let mut demo_override : Bool? = None
  let mut data_override : String? = None
  let mut include_done = true
  let mut i = start
  while i < args.length() {
    match args[i] {
      "--demo" => demo_override = Some(true)
      "--data" => {
        i += 1
        data_override = Some(require_arg(args, i, "--data"))
      }
      "--pending" => include_done = false
      "--all" => include_done = true
      arg =>
        if arg.has_prefix("-") {
          fail("未知参数: \{arg}")
        } else if out_path.is_empty() {
          out_path = arg
        } else {
          fail("多余的参数: \{arg}")
        }
    }
    i += 1
  }
  guard !out_path.is_empty() else {
    fail("请指定导出路径，例如：jiezheyong export bundle.zip")
  }
  let cfg = @inbox.Config::from_env(demo_override?, data_override?)
  let store = @inbox.Store::new(cfg.data_dir, cfg.export_dir)
  @fs.mkdir(cfg.data_dir + "/images", recursive=true, allow_existing=true)
  store.load()
  let zip_bytes = store.build_bundle(include_done~)
  let verified = @archive.read_zip(zip_bytes)
  @fs.write_binary(out_path, zip_bytes)
  println(
    "已导出并校验 \{out_path}（\{verified.length()} 个文件，\{zip_bytes.length()} 字节）",
  )
}

///|
async fn cmd_inspect(args : Array[String], start : Int32) -> Unit {
  guard start < args.length() else {
    fail(
      "请指定要检查的文件路径，例如：jiezheyong inspect examples/compile.png",
    )
  }
  let path = args[start]
  let raw = @fs.read_binary(path)
  let digest = @archive.sha256_hex(raw[:])
  let is_img = (raw.length() >= 8 && raw.has_prefix(b"\x89PNG\r\n\x1a\n")) ||
    (raw.length() >= 3 && raw.has_prefix(b"\xff\xd8\xff"))
  if is_img {
    let info = @imgcheck.inspect(raw)
    println("File:        \{path}")
    println(
      "Format:      \{info.format.ext().to_upper()} (\{info.format.mime()})",
    )
    println(
      "Dimensions:  \{info.width}x\{info.height} (display: \{info.display_width}x\{info.display_height})",
    )
    println("Bit depth:   \{info.bit_depth}")
    println("Alpha:       \{info.has_alpha}")
    println("Orientation: \{info.orientation}")
    if info.dpi_x > 0 {
      println("DPI:         \{info.dpi_x}x\{info.dpi_y}")
    }
    println("Chunks/Segs: \{info.chunk_count}")
    println("Bytes:       \{info.byte_size}")
    println("SHA-256:     \{digest}")
  } else {
    let text = @utf8.decode(raw) catch {
      _ =>
        fail(
          "文件既不是支持的 PNG/JPEG 图片，也不是有效 UTF-8 文本",
        )
    }
    let hl = @highlight.highlight(text)
    println("File:        \{path}")
    println("Language:    \{hl.language.label()} (\{hl.language.id()})")
    println(
      "Lines:       \{hl.metrics.line_count} (\{hl.metrics.non_empty_lines} non-empty, max col \{hl.metrics.max_line_length})",
    )
    println("CRLF:        \{hl.metrics.has_crlf}")
    println("Bytes:       \{raw.length()}")
    println("SHA-256:     \{digest}")
    println("")
    println(hl.to_ansi(max_lines=12))
  }
}

///|
async fn cmd_qr(args : Array[String], start : Int32) -> Unit {
  let mut payload = ""
  let mut svg_out = ""
  let mut level : @qrcode.EcLevel = Medium
  let mut i = start
  while i < args.length() {
    match args[i] {
      "--svg" => {
        i += 1
        svg_out = require_arg(args, i, "--svg")
      }
      "--ec" => {
        i += 1
        let v = require_arg(args, i, "--ec").to_upper()
        level = match v {
          "L" => Low
          "M" => Medium
          "Q" => Quartile
          "H" => High
          _ => fail("纠错等级必须为 L / M / Q / H")
        }
      }
      arg =>
        if arg.has_prefix("-") {
          fail("未知参数: \{arg}")
        } else if payload.is_empty() {
          payload = arg
        } else {
          fail("多余的参数: \{arg}")
        }
    }
    i += 1
  }
  guard !payload.is_empty() else {
    fail(
      "请提供要编码的内容，例如：jiezheyong qr http://192.168.1.42:17861/",
    )
  }
  let qr = @qrcode.encode(payload, ec_level=level)
  qr.verify()
  if !svg_out.is_empty() {
    @fs.write_text(svg_out, qr.to_svg(border=4))
    println(
      "已生成 QR SVG: \{svg_out}（V\{qr.version()} \{qr.size()}x\{qr.size()}, mask=\{qr.mask()}）",
    )
  } else {
    println(
      "QR V\{qr.version()} (\{qr.size()}x\{qr.size()}, mask=\{qr.mask()}, penalty=\{qr.penalty()})",
    )
    println(qr.to_terminal(border=2))
  }
}

///|
async fn cmd_verify(args : Array[String], start : Int32) -> Unit {
  let mut demo_override : Bool? = None
  let mut data_override : String? = None
  let mut i = start
  while i < args.length() {
    match args[i] {
      "--demo" => demo_override = Some(true)
      "--data" => {
        i += 1
        data_override = Some(require_arg(args, i, "--data"))
      }
      other => fail("未知参数: \{other}")
    }
    i += 1
  }
  let cfg = @inbox.Config::from_env(demo_override?, data_override?)
  guard @fs.exists(cfg.data_dir + "/index.json") else {
    println("尚未初始化索引文件：\{cfg.data_dir}/index.json")
    return
  }
  let store = @inbox.Store::new(cfg.data_dir, cfg.export_dir)
  let lines = store.verify_integrity()
  for line in lines {
    println(line)
  }
}

///|
async fn cmd_doctor(args : Array[String], start : Int32) -> Unit {
  let mut demo_override : Bool? = None
  let mut data_override : String? = None
  let mut export_override : String? = None
  let mut i = start
  while i < args.length() {
    match args[i] {
      "--demo" => demo_override = Some(true)
      "--data" => {
        i += 1
        data_override = Some(require_arg(args, i, "--data"))
      }
      "--export" => {
        i += 1
        export_override = Some(require_arg(args, i, "--export"))
      }
      other => fail("未知参数: \{other}")
    }
    i += 1
  }
  let cfg = @inbox.Config::from_env(
    demo_override?,
    data_override?,
    export_override?,
  )
  println("jiezheyong \{@inbox.Version} doctor")
  println(
    "  bind_host:   \{cfg.bind_host} (allowed=\{@inbox.allow_bind(cfg.bind_host)})",
  )
  println("  data_dir:    \{cfg.data_dir} (exists=\{@fs.exists(cfg.data_dir)})")
  println(
    "  export_dir:  \{cfg.export_dir} (exists=\{@fs.exists(cfg.export_dir)})",
  )
  println("  ports:       desktop=\{cfg.desktop_port}, phone=\{cfg.phone_port}")
  println(
    "  assets:      embedded (\{@inbox.web_asset("index.html") is Some(_)})",
  )
  println("  demo_png:    \{@inbox.demo_image().length()} bytes")
  if @fs.exists(cfg.data_dir + "/index.json") {
    let store = @inbox.Store::new(cfg.data_dir, cfg.export_dir)
    for line in store.verify_integrity() {
      println("  verify:      \{line}")
    }
  } else {
    println("  verify:      clean (no index.json yet)")
  }
}

///|
async fn run_cli() -> Unit {
  let args = @env.args()
  if args.length() <= 1 {
    cmd_serve(args, 1)
    return
  }
  match args[1] {
    "-h" | "--help" | "help" => print_help()
    "-v" | "--version" | "version" => println("jiezheyong \{@inbox.Version}")
    "serve" => cmd_serve(args, 2)
    "list" => cmd_list(args, 2)
    "export" => cmd_export(args, 2)
    "inspect" => cmd_inspect(args, 2)
    "qr" => cmd_qr(args, 2)
    "verify" => cmd_verify(args, 2)
    "doctor" => cmd_doctor(args, 2)
    _ => cmd_serve(args, 1)
  }
}

///|
async fn main {
  run_cli() catch {
    e => {
      println("执行失败 / Command failed: \{e}")
      @env.exit(1)
    }
  }
}
