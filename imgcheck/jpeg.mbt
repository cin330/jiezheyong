///|
/// Parse EXIF APP1 payload to extract TIFF IFD0 Orientation (`0x0112`, values 1..=8).
/// Returns `1` (normal orientation) if EXIF is absent or does not specify orientation.
fn parse_exif_orientation(payload : BytesView) -> Int32 {
  if payload.length() < 14 {
    return 1
  }
  // Check "Exif\0\0" header.
  if !(payload[0] == b'E' &&
    payload[1] == b'x' &&
    payload[2] == b'i' &&
    payload[3] == b'f' &&
    payload[4] == b'\x00' &&
    payload[5] == b'\x00') {
    return 1
  }
  let tiff = payload[6:]
  if tiff.length() < 8 {
    return 1
  }
  let little_endian = if tiff[0] == b'I' && tiff[1] == b'I' {
    true
  } else if tiff[0] == b'M' && tiff[1] == b'M' {
    false
  } else {
    return 1
  }
  let magic = if little_endian {
    read_u16_le(tiff, 2)
  } else {
    read_u16_be(tiff, 2)
  }
  if magic != 42 {
    return 1
  }
  let ifd0_raw = if little_endian {
    read_u32_le(tiff, 4)
  } else {
    read_u32_be(tiff, 4)
  }
  if ifd0_raw > 0x7FFFFFFFU {
    return 1
  }
  let ifd0 = ifd0_raw.reinterpret_as_int()
  if ifd0 < 8 || ifd0 + 2 > tiff.length() {
    return 1
  }
  let entries = if little_endian {
    read_u16_le(tiff, ifd0)
  } else {
    read_u16_be(tiff, ifd0)
  }
  let mut cursor = ifd0 + 2
  for _ in 0..<entries {
    if cursor + 12 > tiff.length() {
      break
    }
    let tag = if little_endian {
      read_u16_le(tiff, cursor)
    } else {
      read_u16_be(tiff, cursor)
    }
    let field_type = if little_endian {
      read_u16_le(tiff, cursor + 2)
    } else {
      read_u16_be(tiff, cursor + 2)
    }
    let count = if little_endian {
      read_u32_le(tiff, cursor + 4)
    } else {
      read_u32_be(tiff, cursor + 4)
    }
    if tag == 0x0112 && field_type == 3 && count == 1U {
      let val = if little_endian {
        read_u16_le(tiff, cursor + 8)
      } else {
        read_u16_be(tiff, cursor + 8)
      }
      if val >= 1 && val <= 8 {
        return val
      }
      return 1
    }
    cursor += 12
  }
  1
}

///|
fn jpeg_color_model(components : Int32) -> ColorModel {
  match components {
    1 => Grayscale
    3 => YCbCr
    4 => Cmyk
    other => Unknown(other)
  }
}

///|
fn is_sof_marker(marker : Int32) -> Bool {
  (marker >= 0xC0 && marker <= 0xC3) ||
  (marker >= 0xC5 && marker <= 0xC7) ||
  (marker >= 0xC9 && marker <= 0xCB) ||
  (marker >= 0xCD && marker <= 0xCF)
}

///|
/// Perform full ITU-T T.81 marker-segment and EXIF inspection of a JPEG image.
pub fn inspect_jpeg(
  data : Bytes,
  limits~ : CheckLimits = CheckLimits::default(),
) -> ImageInfo raise ImageError {
  let view = data[:]
  guard view.length() >= 4 && view[0] == b'\xff' && view[1] == b'\xd8' else {
    raise UnknownSignature
  }
  let mut pos = 2
  let mut segment_count = 0
  let mut width = 0
  let mut height = 0
  let mut bit_depth = 0
  let mut color_model = Unknown(0)
  let mut progressive = false
  let mut orientation = 1
  let mut dpi_x = 0
  let mut dpi_y = 0
  let mut saw_sof = false
  let mut saw_sos = false
  let mut saw_eoi = false

  while pos < view.length() {
    // Skip padding 0xFF bytes before marker code.
    guard view[pos] == b'\xff' else {
      raise InvalidHeader("expected JPEG 0xFF marker prefix at offset \{pos}")
    }
    while pos < view.length() && view[pos] == b'\xff' {
      pos += 1
    }
    guard pos < view.length() else { raise Truncated("JPEG marker byte") }
    let marker = view[pos].to_int()
    pos += 1

    // EOI terminates the JPEG bitstream.
    if marker == 0xD9 {
      saw_eoi = true
      break
    }
    // Standalone markers without a length field (TEM and RST0..RST7).
    if marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7) {
      segment_count += 1
      continue
    }
    // Stuffed zero byte outside scan is malformed.
    if marker == 0x00 {
      raise InvalidHeader("unexpected 0xFF00 outside JPEG entropy scan")
    }
    guard pos + 2 <= view.length() else {
      raise Truncated("JPEG segment length")
    }
    let seg_len = read_u16_be(view, pos)
    guard seg_len >= 2 && pos + seg_len <= view.length() else {
      raise Truncated("JPEG segment payload")
    }
    let payload_start = pos + 2
    let payload_end = pos + seg_len
    segment_count += 1

    if marker == 0xE0 && seg_len >= 16 {
      // APP0 JFIF header.
      if view[payload_start] == b'J' &&
        view[payload_start + 1] == b'F' &&
        view[payload_start + 2] == b'I' &&
        view[payload_start + 3] == b'F' &&
        view[payload_start + 4] == b'\x00' {
        let units = view[payload_start + 7].to_int()
        let xden = read_u16_be(view, payload_start + 8)
        let yden = read_u16_be(view, payload_start + 10)
        if units == 1 {
          dpi_x = xden
          dpi_y = yden
        } else if units == 2 {
          dpi_x = (xden * 254 + 50) / 100
          dpi_y = (yden * 254 + 50) / 100
        }
      }
    } else if marker == 0xE1 && orientation == 1 {
      // APP1 EXIF orientation.
      orientation = parse_exif_orientation(view[payload_start:payload_end])
    } else if is_sof_marker(marker) {
      guard seg_len >= 8 else {
        raise InvalidHeader("JPEG SOF segment too short")
      }
      bit_depth = view[payload_start].to_int()
      height = read_u16_be(view, payload_start + 1)
      width = read_u16_be(view, payload_start + 3)
      let components = view[payload_start + 5].to_int()
      guard bit_depth == 8 || bit_depth == 12 || bit_depth == 16 else {
        raise InvalidHeader("unsupported JPEG precision \{bit_depth}")
      }
      guard components >= 1 && components <= 4 else {
        raise InvalidHeader("invalid JPEG component count \{components}")
      }
      check_dimensions(width, height, limits)
      color_model = jpeg_color_model(components)
      progressive = marker == 0xC2 || marker == 0xCA
      saw_sof = true
    } else if marker == 0xDA {
      // Start of Scan: skip scan header, then scan entropy-coded data until next real marker.
      saw_sos = true
      pos = payload_end
      let mut found_next = false
      while pos < view.length() {
        if view[pos] == b'\xff' {
          let mut scan_pos = pos + 1
          while scan_pos < view.length() && view[scan_pos] == b'\xff' {
            scan_pos += 1
          }
          guard scan_pos < view.length() else {
            raise Truncated("JPEG entropy scan")
          }
          let next_code = view[scan_pos].to_int()
          if next_code == 0x00 || (next_code >= 0xD0 && next_code <= 0xD7) {
            // Byte-stuffed 0xFF or restart marker: continue entropy scan.
            pos = scan_pos + 1
          } else {
            // Rewind to the 0xFF preceding the next real marker.
            pos = scan_pos - 1
            found_next = true
            break
          }
        } else {
          pos += 1
        }
      }
      guard found_next else { raise MissingRequiredSection("EOI") }
      continue
    }
    pos = payload_end
  }

  guard saw_sof else { raise MissingRequiredSection("SOF") }
  guard saw_sos else { raise MissingRequiredSection("SOS") }
  guard saw_eoi else { raise MissingRequiredSection("EOI") }
  if pos < view.length() {
    raise TrailingData(view.length() - pos)
  }
  let (display_width, display_height) = if orientation >= 5 && orientation <= 8 {
    (height, width)
  } else {
    (width, height)
  }
  {
    format: Jpeg,
    width,
    height,
    display_width,
    display_height,
    bit_depth,
    color_model,
    has_alpha: false,
    interlaced: false,
    progressive,
    orientation,
    byte_size: view.length(),
    chunk_count: segment_count,
    dpi_x,
    dpi_y,
  }
}
