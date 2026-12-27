///|
/// Compression strategy for entries written into a ZIP archive.
#derive(Eq, @debug.Debug)
pub(all) enum Compression {
  /// Store bytes uncompressed (ZIP method 0).
  Store
  /// Always compress with RFC 1951 DEFLATE (ZIP method 8).
  Deflate
  /// Use DEFLATE if it reduces byte size, otherwise Store.
  Auto
}

///|
/// A single file entry read from or written to a ZIP archive.
#derive(Eq, @debug.Debug)
pub struct ZipEntry {
  name : String
  data : Bytes
  compressed_size : Int32
  uncompressed_size : Int32
  crc32 : UInt32
  method_code : Int32
}

///|
fn write_u16_le(buf : Array[Byte], v : Int32) -> Unit {
  buf.push((v & 0xFF).to_byte())
  buf.push(((v >> 8) & 0xFF).to_byte())
}

///|
fn write_u32_le(buf : Array[Byte], v : UInt32) -> Unit {
  buf.push((v & 0xFFU).reinterpret_as_int().to_byte())
  buf.push(((v >> 8) & 0xFFU).reinterpret_as_int().to_byte())
  buf.push(((v >> 16) & 0xFFU).reinterpret_as_int().to_byte())
  buf.push(((v >> 24) & 0xFFU).reinterpret_as_int().to_byte())
}

///|
fn read_u16_le(view : BytesView, pos : Int32) -> Int32 {
  view[pos].to_int() | (view[pos + 1].to_int() << 8)
}

///|
fn read_u32_le(view : BytesView, pos : Int32) -> UInt32 {
  view[pos].to_uint() |
  (view[pos + 1].to_uint() << 8) |
  (view[pos + 2].to_uint() << 16) |
  (view[pos + 3].to_uint() << 24)
}

///|
/// Convert Unix timestamp in milliseconds to MS-DOS `(time, date)` pair.
fn unix_ms_to_dos(ms : Int64) -> (Int32, Int32) {
  if ms <= 0L {
    // 2026-01-01 00:00:00 default DOS timestamp.
    return (0, ((2026 - 1980) << 9) | (1 << 5) | 1)
  }
  let secs = ms / 1000L
  let days_since_epoch = secs / 86400L
  let sod = (secs % 86400L).to_int()
  let hour = sod / 3600
  let minute = sod % 3600 / 60
  let second = sod % 60
  // Civil date from Unix days (Howard Hinnant's algorithm).
  let z = days_since_epoch + 719468L
  let era = (if z >= 0L { z } else { z - 146096L }) / 146097L
  let doe = z - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let y0 = yoe + era * 400L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let day = (doy - (153L * mp + 2L) / 5L + 1L).to_int()
  let month = (mp + (if mp < 10L { 3L } else { -9L })).to_int()
  let year = (y0 + (if month <= 2 { 1L } else { 0L })).to_int()
  let dos_year = if year < 1980 {
    0
  } else if year > 2107 {
    127
  } else {
    year - 1980
  }
  let dos_time = (hour << 11) | (minute << 5) | (second / 2)
  let dos_date = (dos_year << 9) | (month << 5) | day
  (dos_time, dos_date)
}

///|
/// Validate and normalize an archive path, rejecting absolute paths and `..` ZipSlip segments.
pub fn validate_entry_path(raw : String) -> String raise ArchiveError {
  let path = raw.replace_all(old="\\", new="/")
  guard !path.is_empty() else { raise InvalidPath("empty entry name") }
  guard !path.has_prefix("/") && !path.has_suffix("/") else {
    raise InvalidPath("leading or trailing slash in path: \{raw}")
  }
  guard !path.contains("\u{00}") && !path.contains(":") else {
    raise InvalidPath("disallowed character in path: \{raw}")
  }
  for part in path.split("/") {
    let seg = part.to_owned()
    guard !seg.is_empty() && seg != "." && seg != ".." else {
      raise InvalidPath("unsafe path segment in: \{raw}")
    }
  }
  path
}

///|
priv struct PendingRecord {
  name_bytes : Bytes
  method_code : Int32
  crc : UInt32
  comp_size : Int32
  uncomp_size : Int32
  local_offset : Int32
  dos_time : Int32
  dos_date : Int32
}

///|
/// Incremental PKWARE-compliant ZIP archive builder with UTF-8 filenames and DEFLATE compression.
struct ZipBuilder {
  out : Array[Byte]
  records : Array[PendingRecord]
  names : Map[String, Bool]
}

///|
/// Create an empty `ZipBuilder`.
pub fn ZipBuilder::new() -> ZipBuilder {
  { out: [], records: [], names: Map([]), }
}

///|
/// Add a binary file entry to the ZIP archive.
pub fn ZipBuilder::add_file(
  self : ZipBuilder,
  name : String,
  data : Bytes,
  compression~ : Compression = Auto,
  mtime_ms~ : Int64 = 0L,
) -> Unit raise ArchiveError {
  let clean = validate_entry_path(name)
  guard !self.names.contains(clean) else { raise DuplicateEntry(clean) }
  self.names[clean] = true

  let name_bytes = @utf8.encode(clean)
  let checksum = crc32(data[:])
  let uncomp_size = data.length()
  let (method_code, payload) = match compression {
    Store => (0, data)
    Deflate => (8, deflate(data[:]))
    Auto =>
      if uncomp_size == 0 {
        (0, data)
      } else {
        let compressed = deflate(data[:])
        if compressed.length() < uncomp_size {
          (8, compressed)
        } else {
          (0, data)
        }
      }
  }
  let (dos_time, dos_date) = unix_ms_to_dos(mtime_ms)
  let local_offset = self.out.length()
  let comp_size = payload.length()

  // Local File Header (0x04034b50) with UTF-8 filename flag (0x0800).
  write_u32_le(self.out, 0x04034B50U)
  write_u16_le(self.out, 20) // version needed: 2.0
  write_u16_le(self.out, 0x0800) // UTF-8 filename flag
  write_u16_le(self.out, method_code)
  write_u16_le(self.out, dos_time)
  write_u16_le(self.out, dos_date)
  write_u32_le(self.out, checksum)
  write_u32_le(self.out, comp_size.reinterpret_as_uint())
  write_u32_le(self.out, uncomp_size.reinterpret_as_uint())
  write_u16_le(self.out, name_bytes.length())
  write_u16_le(self.out, 0) // extra length
  for b in name_bytes {
    self.out.push(b)
  }
  for b in payload {
    self.out.push(b)
  }
  self.records.push({
    name_bytes,
    method_code,
    crc: checksum,
    comp_size,
    uncomp_size,
    local_offset,
    dos_time,
    dos_date,
  })
}

///|
/// Add a UTF-8 text file entry to the ZIP archive.
pub fn ZipBuilder::add_text(
  self : ZipBuilder,
  name : String,
  text : String,
  compression~ : Compression = Auto,
  mtime_ms~ : Int64 = 0L,
) -> Unit raise ArchiveError {
  self.add_file(name, @utf8.encode(text), compression~, mtime_ms~)
}

///|
/// Finalize Central Directory and End of Central Directory records, returning the `.zip` bytes.
pub fn ZipBuilder::finish(self : ZipBuilder) -> Bytes {
  let cd_offset = self.out.length()
  for rec in self.records {
    // Central Directory File Header (0x02014b50).
    write_u32_le(self.out, 0x02014B50U)
    write_u16_le(self.out, 0x0314) // made by Unix / ZIP 2.0
    write_u16_le(self.out, 20) // version needed 2.0
    write_u16_le(self.out, 0x0800) // UTF-8 flag
    write_u16_le(self.out, rec.method_code)
    write_u16_le(self.out, rec.dos_time)
    write_u16_le(self.out, rec.dos_date)
    write_u32_le(self.out, rec.crc)
    write_u32_le(self.out, rec.comp_size.reinterpret_as_uint())
    write_u32_le(self.out, rec.uncomp_size.reinterpret_as_uint())
    write_u16_le(self.out, rec.name_bytes.length())
    write_u16_le(self.out, 0) // extra length
    write_u16_le(self.out, 0) // comment length
    write_u16_le(self.out, 0) // disk start
    write_u16_le(self.out, 0) // internal attrs
    write_u32_le(self.out, 0x81A40000U) // external attrs (-rw-r--r--)
    write_u32_le(self.out, rec.local_offset.reinterpret_as_uint())
    for b in rec.name_bytes {
      self.out.push(b)
    }
  }
  let cd_size = self.out.length() - cd_offset
  // End of Central Directory Record (0x06054b50).
  write_u32_le(self.out, 0x06054B50U)
  write_u16_le(self.out, 0) // disk number
  write_u16_le(self.out, 0) // cd start disk
  write_u16_le(self.out, self.records.length())
  write_u16_le(self.out, self.records.length())
  write_u32_le(self.out, cd_size.reinterpret_as_uint())
  write_u32_le(self.out, cd_offset.reinterpret_as_uint())
  write_u16_le(self.out, 0) // comment length
  Bytes::from_array(self.out)
}

///|
/// Parse, decompress, and integrity-verify every entry of a `.zip` archive.
pub fn read_zip(data : Bytes) -> Array[ZipEntry] raise ArchiveError {
  let view = data[:]
  guard view.length() >= 22 else {
    raise InvalidZip("archive shorter than 22-byte EOCD")
  }
  // Locate EOCD signature scanning backward up to 65557 bytes.
  let min_pos = if view.length() > 65557 { view.length() - 65557 } else { 0 }
  let mut eocd = -1
  for p = view.length() - 22; p >= min_pos; p = p - 1 {
    if read_u32_le(view, p) == 0x06054B50U {
      let comment_len = read_u16_le(view, p + 20)
      if p + 22 + comment_len == view.length() {
        eocd = p
        break
      }
    }
  }
  guard eocd >= 0 else { raise InvalidZip("EOCD signature not found") }
  let total_entries = read_u16_le(view, eocd + 10)
  let cd_size = read_u32_le(view, eocd + 12).reinterpret_as_int()
  let cd_offset = read_u32_le(view, eocd + 16).reinterpret_as_int()
  guard cd_offset >= 0 && cd_size >= 0 && cd_offset + cd_size <= eocd else {
    raise InvalidZip("Central Directory range out of bounds")
  }

  let entries : Array[ZipEntry] = []
  let mut cd_pos = cd_offset
  for _ in 0..<total_entries {
    guard cd_pos + 46 <= cd_offset + cd_size else {
      raise InvalidZip("truncated Central Directory header")
    }
    guard read_u32_le(view, cd_pos) == 0x02014B50U else {
      raise InvalidZip("bad Central Directory signature")
    }
    let method_code = read_u16_le(view, cd_pos + 10)
    let expected_crc = read_u32_le(view, cd_pos + 16)
    let comp_size = read_u32_le(view, cd_pos + 20).reinterpret_as_int()
    let uncomp_size = read_u32_le(view, cd_pos + 24).reinterpret_as_int()
    let name_len = read_u16_le(view, cd_pos + 28)
    let extra_len = read_u16_le(view, cd_pos + 30)
    let comment_len = read_u16_le(view, cd_pos + 32)
    let local_off = read_u32_le(view, cd_pos + 42).reinterpret_as_int()
    guard cd_pos + 46 + name_len + extra_len + comment_len <=
      cd_offset + cd_size else {
      raise InvalidZip("Central Directory variable fields out of bounds")
    }
    let raw_name = @utf8.decode(view[cd_pos + 46:cd_pos + 46 + name_len]) catch {
      _ => raise InvalidPath("entry name is not valid UTF-8")
    }
    let name = validate_entry_path(raw_name)
    cd_pos += 46 + name_len + extra_len + comment_len

    // Verify corresponding Local File Header and extract payload.
    guard local_off >= 0 && local_off + 30 <= cd_offset else {
      raise InvalidZip("Local File Header offset out of bounds")
    }
    guard read_u32_le(view, local_off) == 0x04034B50U else {
      raise InvalidZip("bad Local File Header signature for \{name}")
    }
    let l_name_len = read_u16_le(view, local_off + 26)
    let l_extra_len = read_u16_le(view, local_off + 28)
    let payload_start = local_off + 30 + l_name_len + l_extra_len
    guard comp_size >= 0 && payload_start + comp_size <= cd_offset else {
      raise InvalidZip("compressed payload out of bounds for \{name}")
    }
    let comp_view = view[payload_start:payload_start + comp_size]
    let plain = match method_code {
      0 => Bytes::from_array(comp_view.to_array())
      8 => inflate(comp_view)
      other => raise UnsupportedMethod(other)
    }
    guard plain.length() == uncomp_size else {
      raise SizeMismatch(name, uncomp_size, plain.length())
    }
    let actual_crc = crc32(plain[:])
    guard actual_crc == expected_crc else {
      raise CrcMismatch(name, expected_crc, actual_crc)
    }
    entries.push({
      name,
      data: plain,
      compressed_size: comp_size,
      uncompressed_size: uncomp_size,
      crc32: actual_crc,
      method_code,
    })
  }
  entries
}
