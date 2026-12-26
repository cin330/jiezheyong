///|
fn print_help() -> Unit {
  let help =
    #|接着用 (jiezheyong) - Phone-to-desktop LAN inbox
    #|
    #|Usage:
    #|  jiezheyong [--demo] [--bind <private-ipv4>]
    #|  jiezheyong --version | -v
    #|  jiezheyong --help | -h
    #|
    #|Options:
    #|  --demo         Run in isolated loopback demo mode with sample PTA items
    #|  --bind <ip>    Set phone listener IPv4 address (127.0.0.1 or RFC 1918)
    #|  -v, --version  Print version and exit
    #|  -h, --help     Show this help message and exit
    #|
    #|Environment variables:
    #|  JZY_BIND       Phone listen IPv4 address (default: 127.0.0.1, port 17861)
    #|  JZY_DATA       Data directory for index.json and cached images
    #|  JZY_EXPORT     Export directory for saved screenshots
    #|  JZY_DEMO       Set to 1 to force isolated loopback demo mode
  println(help)
}

///|
async fn main {
  let args = @env.args()
  let mut demo_override : Bool? = None
  let mut bind_override : String? = None
  let mut i = 1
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
      "--bind" => {
        guard i + 1 < args.length() else {
          println("缺少 --bind 参数值。运行 --help 查看用法。")
          @env.exit(2)
        }
        i += 1
        bind_override = Some(args[i])
      }
      other => {
        println("未知参数: \{other}。运行 --help 查看用法。")
        @env.exit(2)
      }
    }
    i += 1
  }
  let config = @inbox.Config::from_env(demo_override?, bind_override?)
  @inbox.run_with_config(config) catch {
    e => {
      println("启动失败 / Startup failed: \{e}")
      @env.exit(1)
    }
  }
}
