///|
test "public API workflow for external consumers" {
  assert_eq(@jiezheyong.Version, "0.2.0")
  assert_eq(@jiezheyong.Capacity, 20)
  assert_eq(@jiezheyong.MaxText, 65536)
  assert_eq(@jiezheyong.MaxImage, 10485760)
  assert_eq(
    @jiezheyong.classify("https://mooncakes.io/", false),
    ("link", "mooncakes.io"),
  )
  assert_eq(@jiezheyong.classify("https://mooncakes.io/", true), ("code", ""))
  assert_true(@jiezheyong.allow_bind("127.0.0.1"))
  assert_false(@jiezheyong.allow_bind("8.8.8.8"))
  let pairing = @jiezheyong.Pairing::new()
  let sess = pairing.login(pairing.pin(), 1000L)
  pairing.authorize(sess, 2000L)
  let cfg = @jiezheyong.Config::new(
    data_dir="data",
    export_dir="saved",
    demo=true,
    show_qr=true,
  )
  assert_true(cfg.demo)
  assert_true(cfg.show_qr)
  assert_eq(cfg.desktop_port, @jiezheyong.DefaultDesktopPort)
  assert_eq(cfg.phone_port, @jiezheyong.DefaultPhonePort)
  let info = @jiezheyong.inspect_image(@jiezheyong.demo_image())
  assert_eq(info.width, 580)
  assert_eq(info.height, 230)
  assert_true(@jiezheyong.web_asset("index.html") is Some(_))
}
