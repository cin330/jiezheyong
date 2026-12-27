///|
test "GF(256) algebra and ISO 18004 Reed-Solomon reference vector" {
  // Basic field identities.
  assert_eq(@qrcode.gf_mul(0, 123), 0)
  assert_eq(@qrcode.gf_mul(1, 0xAB), 0xAB)
  assert_eq(@qrcode.gf_mul(0x80, 2), 0x1D) // 0x100 ^ 0x11D = 0x1D
  assert_eq(@qrcode.gf_pow(0), 1)
  assert_eq(@qrcode.gf_pow(8), 0x1D)
  assert_eq(@qrcode.gf_pow(255), 1)
  // ISO/IEC 18004 Annex I example: "HELLO WORLD" in V1-M (16 data + 10 EC codewords).
  let data : Array[Int32] = [
    32, 91, 11, 120, 209, 114, 220, 77, 67, 64, 236, 17, 236, 17, 236, 17,
  ]
  let ec = @qrcode.rs_compute_ec(data, 10)
  assert_eq(ec, [196, 35, 39, 119, 235, 215, 231, 226, 93, 23])
}

///|
test "ISO 18004 BCH format and version info reference values" {
  // M (00) + mask 0 => 0x5412
  assert_eq(@qrcode.format_info_bits(Medium, 0), 0x5412)
  // L (01) + mask 0 => 0x77C4
  assert_eq(@qrcode.format_info_bits(Low, 0), 0x77C4)
  // Version 7 => 0x07C94
  assert_eq(@qrcode.version_info_bits(7), 0x07C94)
  for level in [@qrcode.Low, @qrcode.Medium, @qrcode.Quartile, @qrcode.High] {
    for mask in 0..<8 {
      assert_true(
        @qrcode.verify_format_bits(@qrcode.format_info_bits(level, mask)),
      )
    }
  }
  for v in 7..<=10 {
    assert_true(@qrcode.verify_version_bits(@qrcode.version_info_bits(v)))
  }
  // Single-bit flip must fail BCH verification.
  assert_false(@qrcode.verify_format_bits(0x5412 ^ 1))
  assert_false(@qrcode.verify_version_bits(0x07C94 ^ 4))
}

///|
test "all versions 1..10 module capacities match ISO/IEC 18004 codewords" {
  let expected_bytes = [26, 44, 70, 100, 134, 172, 196, 242, 292, 346]
  for v in 1..<=10 {
    let mods = @qrcode.available_data_modules(v)
    assert_eq(mods / 8, expected_bytes[v - 1])
    for level in [@qrcode.Low, @qrcode.Medium, @qrcode.Quartile, @qrcode.High] {
      assert_eq(@qrcode.total_codewords(v, level), expected_bytes[v - 1])
      assert_true(@qrcode.data_codewords(v, level) > 0)
    }
  }
}

///|
test "explicit mask selection and invalid mask rejection" {
  for m in 0..<8 {
    let qr = @qrcode.encode_with_mask("http://192.168.1.42:17861/", mask=m)
    assert_eq(qr.mask(), m)
    qr.verify()
  }
  let bad : Result[@qrcode.QrCode, @qrcode.QrError] = Ok(
    @qrcode.encode_with_mask("test", mask=8),
  ) catch {
    e => Err(e)
  }
  assert_true(bad is Err(InvalidMask(8)))
}

///|
test "mode detection chooses Numeric, Alphanumeric, or Byte optimally" {
  assert_eq(@qrcode.detect_mode("0123456789"), Numeric)
  assert_eq(@qrcode.detect_mode("HELLO WORLD 2026:A/B"), Alphanumeric)
  assert_eq(@qrcode.detect_mode("http://192.168.1.42:17861/"), Byte)
  assert_eq(@qrcode.detect_mode("接着用"), Byte)
}

///|
test "encode LAN URLs, UTF-8 text, and versions up to V10 with structural verification" {
  for
    sample in [
      "1234567890", "HELLO WORLD", "http://192.168.1.42:17861/", "http://10.152.233.155:17861/",
      "接着用 · 手机到电脑局域网收件箱", "https://github.com/cin330/jiezheyong?tab=readme-ov-file#quickstart",
    ] {
    for level in [@qrcode.Low, @qrcode.Medium, @qrcode.Quartile, @qrcode.High] {
      let qr = @qrcode.encode(sample, ec_level=level)
      qr.verify()
      assert_eq(qr.size(), 17 + 4 * qr.version())
      assert_true(qr.mask() >= 0 && qr.mask() <= 7)
      assert_true(
        qr.dark_count() > 0 && qr.dark_count() < qr.size() * qr.size(),
      )
    }
  }
  // Force Version 7+ (verifies version BCH placement and multi-group RS interleaving).
  let long_url = "https://cin330.github.io/jiezheyong/test/" +
    String::make(70, 'a')
  let qr_v10 = @qrcode.encode(long_url, ec_level=High)
  assert_true(qr_v10.version() >= 7)
  qr_v10.verify()
  let qr_v7 = @qrcode.encode(String::make(120, 'b'), ec_level=Medium)
  assert_true(qr_v7.version() >= 7)
  qr_v7.verify()
}

///|
test "oversized payload raises PayloadTooLarge" {
  let huge = String::make(500, 'x')
  let result : Result[@qrcode.QrCode, @qrcode.QrError] = Ok(
    @qrcode.encode(huge, ec_level=High),
  ) catch {
    e => Err(e)
  }
  assert_true(result is Err(PayloadTooLarge(_, _)))
}

///|
test "SVG, terminal, and ASCII renderers produce valid outputs" {
  let qr = @qrcode.encode("http://127.0.0.1:17861/")
  let svg = qr.to_svg(border=4)
  assert_true(svg.has_prefix("<svg "))
  assert_true(svg.contains("viewBox=\"0 0 \{qr.size() + 8} \{qr.size() + 8}\""))
  assert_true(svg.has_suffix("</svg>"))
  assert_eq(@qrcode.encode_svg("http://127.0.0.1:17861/"), svg)
  let term = qr.to_terminal(border=1)
  assert_true(
    term.contains("█") || term.contains("▀") || term.contains("▄"),
  )
  let ascii = qr.to_ascii(border=1)
  assert_true(ascii.contains("##"))
}
