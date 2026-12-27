///|
fn push_u16_be(buf : Array[Byte], v : Int32) -> Unit {
  buf.push(((v >> 8) & 0xFF).to_byte())
  buf.push((v & 0xFF).to_byte())
}

///|
fn push_u32_be(buf : Array[Byte], v : UInt32) -> Unit {
  buf.push(((v >> 24) & 0xFFU).reinterpret_as_int().to_byte())
  buf.push(((v >> 16) & 0xFFU).reinterpret_as_int().to_byte())
  buf.push(((v >> 8) & 0xFFU).reinterpret_as_int().to_byte())
  buf.push((v & 0xFFU).reinterpret_as_int().to_byte())
}

///|
fn append_png_chunk(buf : Array[Byte], tag : Bytes, payload : Bytes) -> Unit {
  push_u32_be(buf, payload.length().reinterpret_as_uint())
  let start = buf.length()
  for b in tag {
    buf.push(b)
  }
  for b in payload {
    buf.push(b)
  }
  let slice = Bytes::from_array(buf[start:])
  let checksum = @imgcheck.crc32(slice[:])
  push_u32_be(buf, checksum)
}

///|
fn build_valid_png(
  w : Int32,
  h : Int32,
  color_type~ : Int32 = 2,
  bit_depth~ : Int32 = 8,
  include_phys~ : Bool = false,
  include_idat~ : Bool = true,
) -> Bytes {
  let buf : Array[Byte] = []
  for b in b"\x89PNG\r\n\x1a\n" {
    buf.push(b)
  }
  let ihdr : Array[Byte] = []
  push_u32_be(ihdr, w.reinterpret_as_uint())
  push_u32_be(ihdr, h.reinterpret_as_uint())
  ihdr.push(bit_depth.to_byte())
  ihdr.push(color_type.to_byte())
  ihdr.push(b'\x00')
  ihdr.push(b'\x00')
  ihdr.push(b'\x00')
  append_png_chunk(buf, b"IHDR", Bytes::from_array(ihdr))
  if color_type == 3 {
    append_png_chunk(buf, b"PLTE", b"\xff\x00\x00\x00\xff\x00")
  }
  if include_phys {
    let phys : Array[Byte] = []
    push_u32_be(phys, 2835U) // ~72 DPI
    push_u32_be(phys, 2835U)
    phys.push(b'\x01')
    append_png_chunk(buf, b"pHYs", Bytes::from_array(phys))
  }
  if include_idat {
    append_png_chunk(buf, b"IDAT", b"\x78\x9c\x63\x00\x00\x00\x02\x00\x01")
  }
  append_png_chunk(buf, b"IEND", b"")
  Bytes::from_array(buf)
}

///|
fn build_valid_jpeg(
  w : Int32,
  h : Int32,
  progressive~ : Bool = false,
  orientation~ : Int32 = 0,
  little_endian~ : Bool = true,
  dpi~ : Int32 = 0,
) -> Bytes {
  let buf : Array[Byte] = [b'\xff', b'\xd8']
  if dpi > 0 {
    // APP0 JFIF segment (16 bytes including length).
    buf.push(b'\xff')
    buf.push(b'\xe0')
    push_u16_be(buf, 16)
    for b in b"JFIF\x00\x01\x01\x01" {
      buf.push(b)
    }
    push_u16_be(buf, dpi)
    push_u16_be(buf, dpi)
    buf.push(b'\x00')
    buf.push(b'\x00')
  }
  if orientation > 0 {
    // APP1 EXIF segment with single IFD0 tag 0x0112 (Orientation).
    let exif : Array[Byte] = []
    for b in b"Exif\x00\x00" {
      exif.push(b)
    }
    if little_endian {
      for
        b in b"II\x2a\x00\x08\x00\x00\x00\x01\x00\x12\x01\x03\x00\x01\x00\x00\x00" {
        exif.push(b)
      }
      exif.push(orientation.to_byte())
      exif.push(b'\x00')
      exif.push(b'\x00')
      exif.push(b'\x00')
    } else {
      for
        b in b"MM\x00\x2a\x00\x00\x00\x08\x00\x01\x01\x12\x00\x03\x00\x00\x00\x01" {
        exif.push(b)
      }
      exif.push(b'\x00')
      exif.push(orientation.to_byte())
      exif.push(b'\x00')
      exif.push(b'\x00')
    }
    buf.push(b'\xff')
    buf.push(b'\xe1')
    push_u16_be(buf, exif.length() + 2)
    for b in exif {
      buf.push(b)
    }
  }
  // SOF0 (0xC0) or SOF2 (0xC2) with 3 YCbCr components.
  buf.push(b'\xff')
  buf.push(if progressive { b'\xc2' } else { b'\xc0' })
  push_u16_be(buf, 17)
  buf.push(b'\x08') // 8-bit precision
  push_u16_be(buf, h)
  push_u16_be(buf, w)
  buf.push(b'\x03') // 3 components
  for b in b"\x01\x11\x00\x02\x11\x01\x03\x11\x01" {
    buf.push(b)
  }
  // SOS (0xDA) + entropy scan containing byte-stuffed 0xFF 0x00 and RST0 0xFF 0xD0.
  buf.push(b'\xff')
  buf.push(b'\xda')
  push_u16_be(buf, 12)
  for b in b"\x03\x01\x00\x02\x11\x03\x11\x00\x3f\x00" {
    buf.push(b)
  }
  for b in b"\x12\xff\x00\x34\xff\xd0\x56" {
    buf.push(b)
  }
  // EOI (0xD9).
  buf.push(b'\xff')
  buf.push(b'\xd9')
  Bytes::from_array(buf)
}

///|
test "IEEE 802.3 CRC-32 standard check vector" {
  assert_eq(@imgcheck.crc32(b"123456789"[:]), 0xCBF43926U)
  assert_eq(@imgcheck.crc32(b""[:]), 0U)
}

///|
test "valid PNG inspection extracts dimensions, color model, alpha and DPI" {
  let png = build_valid_png(
    800,
    600,
    color_type=6,
    bit_depth=8,
    include_phys=true,
  )
  let info = @imgcheck.inspect(png)
  assert_eq(info.format, Png)
  assert_eq(info.format.ext(), "png")
  assert_eq(info.format.mime(), "image/png")
  assert_eq(info.width, 800)
  assert_eq(info.height, 600)
  assert_eq(info.display_width, 800)
  assert_eq(info.display_height, 600)
  assert_eq(info.bit_depth, 8)
  assert_eq(info.color_model, Rgba)
  assert_true(info.has_alpha)
  assert_eq(info.dpi_x, 72)
  assert_eq(info.dpi_y, 72)
  assert_eq(info.chunk_count, 4)
}

///|
test "PNG structural rejections: bad CRC, missing IDAT, pixel bomb, trailing bytes" {
  // Corrupt 1 byte inside IHDR to trigger CRC mismatch.
  let good = build_valid_png(64, 64)
  let mut_bytes = good.to_array()
  mut_bytes[20] = (mut_bytes[20].to_int() ^ 1).to_byte()
  let bad_crc : Result[@imgcheck.ImageInfo, @imgcheck.ImageError] = Ok(
    @imgcheck.inspect(Bytes::from_array(mut_bytes)),
  ) catch {
    e => Err(e)
  }
  assert_true(bad_crc is Err(BadCrc("IHDR", _, _)))
  // Missing IDAT chunk.
  let no_idat : Result[@imgcheck.ImageInfo, @imgcheck.ImageError] = Ok(
    @imgcheck.inspect(build_valid_png(32, 32, include_idat=false)),
  ) catch {
    e => Err(e)
  }
  assert_true(no_idat is Err(MissingRequiredSection("IDAT")))
  // Pixel bomb (20000x20000 exceeds default 16384/64M limits).
  let bomb : Result[@imgcheck.ImageInfo, @imgcheck.ImageError] = Ok(
    @imgcheck.inspect(build_valid_png(20000, 20000)),
  ) catch {
    e => Err(e)
  }
  match bomb {
    Err(err) => {
      assert_eq(err.http_status(), 413)
      assert_true(err is PixelBomb(20000, 20000, _))
    }
    Ok(_) => fail("pixel bomb accepted")
  }
  // Trailing bytes after IEND.
  let trailing = good.to_array()
  trailing.push(b'\x00')
  let trail_res : Result[@imgcheck.ImageInfo, @imgcheck.ImageError] = Ok(
    @imgcheck.inspect(Bytes::from_array(trailing)),
  ) catch {
    e => Err(e)
  }
  assert_true(trail_res is Err(TrailingData(1)))
}

///|
test "JPEG baseline, progressive, JFIF DPI, and EXIF LE/BE orientation rotation" {
  let jpg_le = build_valid_jpeg(
    1200,
    800,
    orientation=6,
    little_endian=true,
    dpi=144,
  )
  let info_le = @imgcheck.inspect(jpg_le)
  assert_eq(info_le.format, Jpeg)
  assert_eq(info_le.format.ext(), "jpg")
  assert_eq(info_le.format.mime(), "image/jpeg")
  assert_eq(info_le.width, 1200)
  assert_eq(info_le.height, 800)
  // Orientation 6 = 90 deg rotation -> display dimensions swapped!
  assert_eq(info_le.display_width, 800)
  assert_eq(info_le.display_height, 1200)
  assert_eq(info_le.orientation, 6)
  assert_eq(info_le.dpi_x, 144)
  assert_false(info_le.progressive)

  let jpg_be = build_valid_jpeg(
    640,
    480,
    progressive=true,
    orientation=8,
    little_endian=false,
  )
  let info_be = @imgcheck.inspect(jpg_be)
  assert_true(info_be.progressive)
  assert_eq(info_be.orientation, 8)
  assert_eq(info_be.display_width, 480)
  assert_eq(info_be.display_height, 640)
}

///|
test "JPEG rejections: empty, unknown signature, too large, missing EOI" {
  let empty_res : Result[@imgcheck.ImageInfo, @imgcheck.ImageError] = Ok(
    @imgcheck.inspect(b""),
  ) catch {
    e => Err(e)
  }
  assert_true(empty_res is Err(EmptyData))
  let bad_sig : Result[@imgcheck.ImageInfo, @imgcheck.ImageError] = Ok(
    @imgcheck.inspect(b"GIF89a.........."),
  ) catch {
    e => Err(e)
  }
  assert_true(bad_sig is Err(UnknownSignature))
  let small_limit = @imgcheck.CheckLimits::new(max_bytes=16)
  let big : Result[@imgcheck.ImageInfo, @imgcheck.ImageError] = Ok(
    @imgcheck.inspect(build_valid_jpeg(16, 16), limits=small_limit),
  ) catch {
    e => Err(e)
  }
  match big {
    Err(err) => assert_eq(err.http_status(), 413)
    Ok(_) => fail("oversized image accepted")
  }
  // Truncate EOI off a valid JPEG.
  let valid = build_valid_jpeg(32, 32)
  let no_eoi_bytes = Bytes::from_array(valid.to_array()[:valid.length() - 2])
  let no_eoi : Result[@imgcheck.ImageInfo, @imgcheck.ImageError] = Ok(
    @imgcheck.inspect(no_eoi_bytes),
  ) catch {
    e => Err(e)
  }
  assert_true(no_eoi is Err(MissingRequiredSection("EOI")))
}
