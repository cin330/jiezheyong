///|
test "SHA-256 matches FIPS 180-4 official test vectors" {
  assert_eq(
    @archive.sha256_hex(b""[:]),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
  assert_eq(
    @archive.sha256_hex(b"abc"[:]),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  assert_eq(
    @archive.sha256_hex(
      b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"[:],
    ),
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
  )
}

///|
test "CRC-32 and RFC 1951 DEFLATE/INFLATE round-trip with real compression" {
  assert_eq(@archive.crc32(b"123456789"[:]), 0xCBF43926U)
  // Empty input round-trip.
  let empty_comp = @archive.deflate(b""[:])
  assert_eq(@archive.inflate(empty_comp[:]), b"")
  // Repetitive source code compresses significantly and round-trips losslessly.
  let repeated = StringBuilder()
  for i in 0..<40 {
    repeated.write_string("int line_\{i} = compute_sum(alpha, beta);\n")
  }
  let raw = @utf8.encode(repeated.to_string())
  let comp = @archive.deflate(raw[:])
  assert_true(comp.length() < raw.length() / 2)
  assert_eq(@archive.inflate(comp[:]), raw)
  // UTF-8 Chinese text round-trip.
  let zh = @utf8.encode(
    "接着用：手机把编译报错截图、题目链接和代码发给电脑，回到桌前继续处理！\n" +
    "接着用：手机把编译报错截图、题目链接和代码发给电脑，回到桌前继续处理！\n",
  )
  assert_eq(@archive.inflate(@archive.deflate(zh[:])[:]), zh)
}

///|
test "ZIP write and read round-trip across Store, Deflate, Auto and UTF-8 names" {
  let builder = @archive.ZipBuilder::new()
  let code = "#include <stdio.h>\n" + String::make(200, 'a') + "\n"
  builder.add_text(
    "代码/main.c",
    code,
    compression=Deflate,
    mtime_ms=1766700000000L,
  )
  builder.add_file("raw.bin", b"\x89PNG\r\n\x1a\n12345", compression=Store)
  builder.add_text("empty.txt", "", compression=Auto)
  let bytes = builder.finish()
  let entries = @archive.read_zip(bytes)
  assert_eq(entries.length(), 3)
  assert_eq(entries[0].name, "代码/main.c")
  assert_eq(entries[0].method_code, 8)
  assert_true(entries[0].compressed_size < entries[0].uncompressed_size)
  assert_eq(@utf8.decode(entries[0].data), code)
  assert_eq(entries[1].name, "raw.bin")
  assert_eq(entries[1].method_code, 0)
  assert_eq(entries[1].data, b"\x89PNG\r\n\x1a\n12345")
  assert_eq(entries[2].name, "empty.txt")
  assert_eq(entries[2].data, b"")
}

///|
test "ZIP security: ZipSlip rejection, duplicate name rejection, and CRC corruption detection" {
  for bad in ["", "/etc/passwd", "../evil.txt", "a/../b", "C:/win.ini", "a/"] {
    let res : Result[String, @archive.ArchiveError] = Ok(
      @archive.validate_entry_path(bad),
    ) catch {
      e => Err(e)
    }
    assert_true(res is Err(InvalidPath(_)))
  }
  let dup = @archive.ZipBuilder::new()
  dup.add_text("a.txt", "one")
  let dup_res : Result[Unit, @archive.ArchiveError] = Ok(
    dup.add_text("a.txt", "two"),
  ) catch {
    e => Err(e)
  }
  assert_true(dup_res is Err(DuplicateEntry("a.txt")))

  // Corrupt one byte of stored entry payload and confirm CRC mismatch is caught.
  let b = @archive.ZipBuilder::new()
  b.add_file("check.txt", b"hello world", compression=Store)
  let raw_zip = b.finish().to_array()
  // Local header is 30 + len("check.txt")=9 = 39 bytes; payload begins at offset 39.
  raw_zip[39] = (raw_zip[39].to_int() ^ 1).to_byte()
  let bad_crc : Result[Array[@archive.ZipEntry], @archive.ArchiveError] = Ok(
    @archive.read_zip(Bytes::from_array(raw_zip)),
  ) catch {
    e => Err(e)
  }
  assert_true(bad_crc is Err(CrcMismatch("check.txt", _, _)))
}

///|
test "build_zip_bundle packages Markdown, SHA-256 manifest, code and screenshots" {
  let items : Array[@archive.BundleItem] = [
    @archive.BundleItem::new(
      id="0123456789abcdef0123456789abcdef",
      kind="image",
      received=1766700001000L,
      done=false,
      text="",
      host="",
      lang="",
      ext="png",
      width=580,
      height=230,
      image_data=Some(b"\x89PNG\r\n\x1a\nFAKE"),
    ),
    @archive.BundleItem::new(
      id="abcdef0123456789abcdef0123456789",
      kind="link",
      received=1766700002000L,
      done=false,
      text="https://pintia.cn/problem-sets/42",
      host="pintia.cn",
      lang="",
      ext="",
      width=0,
      height=0,
      image_data=None,
    ),
    @archive.BundleItem::new(
      id="fedcba9876543210fedcba9876543210",
      kind="code",
      received=1766700003000L,
      done=true,
      text="#include <stdio.h>\nint main(void) { return 0; }\n",
      host="",
      lang="c",
      ext="",
      width=0,
      height=0,
      image_data=None,
    ),
  ]
  let zip_bytes = @archive.build_zip_bundle(
    items,
    exported_at_ms=1766700005000L,
  )
  let entries = @archive.read_zip(zip_bytes)
  assert_eq(entries.length(), 5)
  assert_eq(entries[0].name, "README.md")
  let md = @utf8.decode(entries[0].data)
  assert_true(md.contains("580 × 230"))
  assert_true(md.contains("```c"))
  assert_true(md.contains("pintia.cn"))
  assert_eq(entries[1].name, "images/01-0123456789abcdef0123456789abcdef.png")
  assert_eq(entries[1].method_code, 0)
  assert_eq(entries[3].name, "items/03-code.c")
  assert_eq(entries[4].name, "manifest.json")
  let manifest_txt = @utf8.decode(entries[4].data)
  assert_true(manifest_txt.contains("jiezheyong-bundle"))
  assert_true(manifest_txt.contains("sha256"))
}
