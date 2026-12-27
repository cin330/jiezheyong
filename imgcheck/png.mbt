///|
fn valid_png_color_depth(color_type : Int32, bit_depth : Int32) -> Bool {
  match color_type {
    0 =>
      bit_depth == 1 ||
      bit_depth == 2 ||
      bit_depth == 4 ||
      bit_depth == 8 ||
      bit_depth == 16
    2 => bit_depth == 8 || bit_depth == 16
    3 => bit_depth == 1 || bit_depth == 2 || bit_depth == 4 || bit_depth == 8
    4 => bit_depth == 8 || bit_depth == 16
    6 => bit_depth == 8 || bit_depth == 16
    _ => false
  }
}

///|
fn png_color_model(color_type : Int32) -> ColorModel {
  match color_type {
    0 => Grayscale
    2 => Rgb
    3 => Indexed
    4 => GrayscaleAlpha
    6 => Rgba
    other => Unknown(other)
  }
}

///|
fn chunk_name(data : BytesView, pos : Int32) -> String {
  let buf = StringBuilder()
  for i in 0..<4 {
    let b = data[pos + i].to_int()
    if b >= 32 && b <= 126 {
      buf.write_char(Int32::unsafe_to_char(b))
    } else {
      buf.write_char('?')
    }
  }
  buf.to_string()
}

///|
/// Perform full RFC 2083 structural and per-chunk CRC-32 inspection of a PNG image.
pub fn inspect_png(
  data : Bytes,
  limits~ : CheckLimits = CheckLimits::default(),
) -> ImageInfo raise ImageError {
  let view = data[:]
  guard view.length() >= 8 && view.has_prefix(b"\x89PNG\r\n\x1a\n") else {
    raise UnknownSignature
  }
  let mut pos = 8
  let mut chunk_count = 0
  let mut width = 0
  let mut height = 0
  let mut bit_depth = 0
  let mut color_type = -1
  let mut has_alpha = false
  let mut interlaced = false
  let mut has_plte = false
  let mut has_idat = false
  let mut saw_iend = false
  let mut dpi_x = 0
  let mut dpi_y = 0

  while pos < view.length() {
    guard pos + 12 <= view.length() else { raise Truncated("PNG chunk header") }
    let raw_len = read_u32_be(view, pos)
    guard raw_len <= 0x7FFFFFFFU else {
      raise InvalidHeader("PNG chunk length overflow")
    }
    let len = raw_len.reinterpret_as_int()
    let name = chunk_name(view, pos + 4)
    let data_start = pos + 8
    let crc_pos = data_start + len
    guard crc_pos + 4 <= view.length() else {
      raise Truncated("PNG chunk \{name}")
    }
    let stored_crc = read_u32_be(view, crc_pos)
    let calc_crc = crc32(view[pos + 4:crc_pos])
    guard stored_crc == calc_crc else {
      raise BadCrc(name, stored_crc, calc_crc)
    }
    chunk_count += 1
    if chunk_count == 1 {
      guard name == "IHDR" && len == 13 else {
        raise InvalidHeader("first PNG chunk must be 13-byte IHDR")
      }
      let raw_w = read_u32_be(view, data_start)
      let raw_h = read_u32_be(view, data_start + 4)
      guard raw_w <= 0x7FFFFFFFU && raw_h <= 0x7FFFFFFFU else {
        raise InvalidDimensions(0, 0)
      }
      width = raw_w.reinterpret_as_int()
      height = raw_h.reinterpret_as_int()
      check_dimensions(width, height, limits)
      bit_depth = view[data_start + 8].to_int()
      color_type = view[data_start + 9].to_int()
      let compression = view[data_start + 10].to_int()
      let filter = view[data_start + 11].to_int()
      let interlace = view[data_start + 12].to_int()
      guard valid_png_color_depth(color_type, bit_depth) else {
        raise InvalidHeader(
          "unsupported PNG color_type=\{color_type}, bit_depth=\{bit_depth}",
        )
      }
      guard compression == 0 &&
        filter == 0 &&
        (interlace == 0 || interlace == 1) else {
        raise InvalidHeader("invalid PNG compression/filter/interlace byte")
      }
      interlaced = interlace == 1
      has_alpha = color_type == 4 || color_type == 6
    } else if name == "IHDR" {
      raise InvalidHeader("duplicate IHDR chunk")
    } else if name == "PLTE" {
      guard len >= 3 && len <= 768 && len % 3 == 0 else {
        raise InvalidHeader("invalid PLTE palette length")
      }
      has_plte = true
    } else if name == "tRNS" {
      has_alpha = true
    } else if name == "IDAT" {
      has_idat = true
    } else if name == "pHYs" && len == 9 {
      let ppu_x = read_u32_be(view, data_start)
      let ppu_y = read_u32_be(view, data_start + 4)
      let unit = view[data_start + 8].to_int()
      if unit == 1 {
        // Convert pixels per meter to DPI (1 inch = 0.0254 m).
        dpi_x = ((ppu_x.to_int64() * 254L + 5000L) / 10000L).to_int()
        dpi_y = ((ppu_y.to_int64() * 254L + 5000L) / 10000L).to_int()
      }
    } else if name == "IEND" {
      guard len == 0 else { raise InvalidHeader("IEND chunk must be empty") }
      saw_iend = true
      pos = crc_pos + 4
      break
    }
    pos = crc_pos + 4
  }

  guard chunk_count > 0 && color_type >= 0 else {
    raise MissingRequiredSection("IHDR")
  }
  if color_type == 3 {
    guard has_plte else { raise MissingRequiredSection("PLTE") }
  }
  guard has_idat else { raise MissingRequiredSection("IDAT") }
  guard saw_iend else { raise MissingRequiredSection("IEND") }
  if pos < view.length() {
    raise TrailingData(view.length() - pos)
  }
  {
    format: Png,
    width,
    height,
    display_width: width,
    display_height: height,
    bit_depth,
    color_model: png_color_model(color_type),
    has_alpha,
    interlaced,
    progressive: false,
    orientation: 1,
    byte_size: view.length(),
    chunk_count,
    dpi_x,
    dpi_y,
  }
}
