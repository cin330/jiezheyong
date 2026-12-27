///|
priv struct BitBuffer {
  bits : Array[Int32]
}

///|
fn BitBuffer::new() -> BitBuffer {
  { bits: [], }
}

///|
fn BitBuffer::push_bits(self : BitBuffer, value : Int32, width : Int32) -> Unit {
  for i = width - 1; i >= 0; i = i - 1 {
    self.bits.push((value >> i) & 1)
  }
}

///|
fn BitBuffer::length(self : BitBuffer) -> Int32 {
  self.bits.length()
}

///|
fn payload_bit_length(
  text : String,
  bytes : Bytes,
  mode : Mode,
  version : Int32,
) -> Int32 {
  let header = 4 + count_bits(version, mode)
  match mode {
    Numeric => {
      let n = text.length()
      header +
      n / 3 * 10 +
      (if n % 3 == 2 { 7 } else if n % 3 == 1 { 4 } else { 0 })
    }
    Alphanumeric => {
      let n = text.length()
      header + n / 2 * 11 + (if n % 2 == 1 { 6 } else { 0 })
    }
    Byte => header + bytes.length() * 8
  }
}

///|
/// Choose the smallest version `1..=10` that fits `text` at `ec_level`.
fn select_version(
  text : String,
  bytes : Bytes,
  mode : Mode,
  ec_level : EcLevel,
) -> Int32 raise QrError {
  for v in 1..<=MaxVersion {
    let spec = ec_spec(v, ec_level)
    let needed = payload_bit_length(text, bytes, mode, v)
    if needed <= spec.data_codewords() * 8 {
      return v
    }
  }
  let max_spec = ec_spec(MaxVersion, ec_level)
  let needed = payload_bit_length(text, bytes, mode, MaxVersion)
  raise PayloadTooLarge(needed, max_spec.data_codewords() * 8)
}

///|
/// Encode data codewords with mode indicator, length, terminator, and pad bytes.
fn encode_data_codewords(
  text : String,
  bytes : Bytes,
  mode : Mode,
  version : Int32,
  capacity_bytes : Int32,
) -> Array[Int32] {
  let buf = BitBuffer::new()
  buf.push_bits(mode_indicator(mode), 4)
  match mode {
    Numeric => {
      let digits : Array[Int32] = []
      for c in text {
        digits.push(c.to_int() - '0'.to_int())
      }
      buf.push_bits(digits.length(), count_bits(version, Numeric))
      let mut i = 0
      while i + 3 <= digits.length() {
        let v = digits[i] * 100 + digits[i + 1] * 10 + digits[i + 2]
        buf.push_bits(v, 10)
        i += 3
      }
      if digits.length() - i == 2 {
        buf.push_bits(digits[i] * 10 + digits[i + 1], 7)
      } else if digits.length() - i == 1 {
        buf.push_bits(digits[i], 4)
      }
    }
    Alphanumeric => {
      let vals : Array[Int32] = []
      for c in text {
        vals.push(alphanumeric_value(c).unwrap_or(0))
      }
      buf.push_bits(vals.length(), count_bits(version, Alphanumeric))
      let mut i = 0
      while i + 2 <= vals.length() {
        buf.push_bits(vals[i] * 45 + vals[i + 1], 11)
        i += 2
      }
      if i < vals.length() {
        buf.push_bits(vals[i], 6)
      }
    }
    Byte => {
      buf.push_bits(bytes.length(), count_bits(version, Byte))
      for b in bytes {
        buf.push_bits(b.to_int(), 8)
      }
    }
  }
  let cap_bits = capacity_bytes * 8
  let rem_bits = cap_bits - buf.length()
  let term = if rem_bits < 4 { rem_bits } else { 4 }
  if term > 0 {
    buf.push_bits(0, term)
  }
  while buf.length() % 8 != 0 {
    buf.push_bits(0, 1)
  }
  let codewords : Array[Int32] = []
  let mut idx = 0
  while idx < buf.length() {
    let mut byte = 0
    for b in 0..<8 {
      byte = (byte << 1) | buf.bits[idx + b]
    }
    codewords.push(byte)
    idx += 8
  }
  let mut pad_toggle = true
  while codewords.length() < capacity_bytes {
    codewords.push(if pad_toggle { 0xEC } else { 0x11 })
    pad_toggle = !pad_toggle
  }
  codewords
}

///|
/// Split data codewords into RS blocks, compute EC codewords, and interleave
/// according to ISO/IEC 18004 Section 8.6.
fn interleave_blocks(data : Array[Int32], spec : EcSpec) -> Array[Int32] {
  let data_blocks : Array[Array[Int32]] = []
  let ec_blocks : Array[Array[Int32]] = []
  let mut offset = 0
  for _ in 0..<spec.g1_blocks {
    let blk : Array[Int32] = []
    for _ in 0..<spec.g1_data {
      blk.push(data[offset])
      offset += 1
    }
    ec_blocks.push(rs_compute_ec(blk, spec.ec_per_block))
    data_blocks.push(blk)
  }
  for _ in 0..<spec.g2_blocks {
    let blk : Array[Int32] = []
    for _ in 0..<spec.g2_data {
      blk.push(data[offset])
      offset += 1
    }
    ec_blocks.push(rs_compute_ec(blk, spec.ec_per_block))
    data_blocks.push(blk)
  }
  let max_data = if spec.g2_blocks > 0 { spec.g2_data } else { spec.g1_data }
  let out : Array[Int32] = []
  for col in 0..<max_data {
    for blk in data_blocks {
      if col < blk.length() {
        out.push(blk[col])
      }
    }
  }
  for col in 0..<spec.ec_per_block {
    for blk in ec_blocks {
      out.push(blk[col])
    }
  }
  out
}

///|
/// Encode a UTF-8 string into a QR Code symbol, automatically selecting the
/// compact mode, minimum version (`1..=10`), and optimal ISO mask pattern.
pub fn encode(
  text : String,
  ec_level~ : EcLevel = Medium,
) -> QrCode raise QrError {
  let bytes = @utf8.encode(text)
  let mode = detect_mode(text)
  let version = select_version(text, bytes, mode, ec_level)
  let spec = ec_spec(version, ec_level)
  let data = encode_data_codewords(
    text,
    bytes,
    mode,
    version,
    spec.data_codewords(),
  )
  let final_codewords = interleave_blocks(data, spec)
  build_best_matrix(version, ec_level, mode, final_codewords)
}

///|
/// Encode a UTF-8 string using an explicit mask pattern (`0..=7`).
pub fn encode_with_mask(
  text : String,
  mask~ : Int32,
  ec_level~ : EcLevel = Medium,
) -> QrCode raise QrError {
  guard mask >= 0 && mask <= 7 else { raise InvalidMask(mask) }
  let bytes = @utf8.encode(text)
  let mode = detect_mode(text)
  let version = select_version(text, bytes, mode, ec_level)
  let spec = ec_spec(version, ec_level)
  let data = encode_data_codewords(
    text,
    bytes,
    mode,
    version,
    spec.data_codewords(),
  )
  let final_codewords = interleave_blocks(data, spec)
  build_matrix_with_mask(version, ec_level, mode, final_codewords, mask)
}

///|
/// Encode raw arbitrary bytes using QR Byte mode.
pub fn encode_bytes(
  bytes : Bytes,
  ec_level~ : EcLevel = Medium,
) -> QrCode raise QrError {
  let version = select_version("", bytes, Byte, ec_level)
  let spec = ec_spec(version, ec_level)
  let data = encode_data_codewords(
    "",
    bytes,
    Byte,
    version,
    spec.data_codewords(),
  )
  let final_codewords = interleave_blocks(data, spec)
  build_best_matrix(version, ec_level, Byte, final_codewords)
}
