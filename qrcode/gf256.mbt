///|
/// Primitive polynomial for QR Code GF(256): x^8 + x^4 + x^3 + x^2 + 1 = 0x11D.
const GfPoly : Int32 = 0x11D

///|
priv struct GfTables {
  exp : FixedArray[Int32]
  log : FixedArray[Int32]
}

///|
fn build_gf_tables() -> GfTables {
  let exp = FixedArray::make(512, 0)
  let log = FixedArray::make(256, 0)
  let mut x = 1
  for i in 0..<255 {
    exp[i] = x
    exp[i + 255] = x
    log[x] = i
    x = x << 1
    if (x & 0x100) != 0 {
      x = x ^ GfPoly
    }
  }
  exp[510] = 1
  exp[511] = 2
  { exp, log, }
}

///|
let gf : GfTables = build_gf_tables()

///|
/// Multiply two elements in GF(2^8) modulo 0x11D.
pub fn gf_mul(a : Int32, b : Int32) -> Int32 {
  if a == 0 || b == 0 {
    0
  } else {
    gf.exp[gf.log[a & 0xFF] + gf.log[b & 0xFF]]
  }
}

///|
/// Compute alpha^exp in GF(2^8).
pub fn gf_pow(exp : Int32) -> Int32 {
  let mut k = exp % 255
  if k < 0 {
    k += 255
  }
  gf.exp[k]
}

///|
/// Construct the Reed-Solomon generator polynomial of degree `degree`:
/// `prod_{i=0}^{degree-1} (x - alpha^i)` with coefficients from highest degree to lowest.
pub fn rs_generator(degree : Int32) -> Array[Int32] {
  let mut poly : Array[Int32] = [1]
  for i in 0..<degree {
    let root = gf_pow(i)
    let next = Array::make(poly.length() + 1, 0)
    for j in 0..<poly.length() {
      next[j] = next[j] ^ poly[j]
      next[j + 1] = next[j + 1] ^ gf_mul(poly[j], root)
    }
    poly = next
  }
  poly
}

///|
/// Compute `ec_count` Reed-Solomon error correction codewords for `data`.
pub fn rs_compute_ec(data : Array[Int32], ec_count : Int32) -> Array[Int32] {
  let gen = rs_generator(ec_count)
  let rem = Array::make(ec_count, 0)
  for byte in data {
    let factor = (byte & 0xFF) ^ rem[0]
    for i in 0..<(ec_count - 1) {
      rem[i] = rem[i + 1]
    }
    rem[ec_count - 1] = 0
    if factor != 0 {
      for i in 0..<ec_count {
        rem[i] = rem[i] ^ gf_mul(gen[i + 1], factor)
      }
    }
  }
  rem
}

///|
/// Compute the 15-bit BCH(15, 5) format information word for `(ec_level, mask)`.
pub fn format_info_bits(ec_level : EcLevel, mask : Int32) -> Int32 {
  let ec_bits = match ec_level {
    Low => 1
    Medium => 0
    Quartile => 3
    High => 2
  }
  let data = (ec_bits << 3) | (mask & 7)
  let mut rem = data << 10
  for i = 14; i >= 10; i = i - 1 {
    if ((rem >> i) & 1) != 0 {
      rem = rem ^ (0x537 << (i - 10))
    }
  }
  ((data << 10) | rem) ^ 0x5412
}

///|
/// Compute the 18-bit BCH(18, 6) version information word for versions 7..=10.
pub fn version_info_bits(version : Int32) -> Int32 {
  let mut rem = version << 12
  for i = 17; i >= 12; i = i - 1 {
    if ((rem >> i) & 1) != 0 {
      rem = rem ^ (0x1F25 << (i - 12))
    }
  }
  (version << 12) | rem
}

///|
/// Verify a 15-bit format word has zero BCH(15, 5) syndrome after unmasking `0x5412`.
pub fn verify_format_bits(bits : Int32) -> Bool {
  let mut v = (bits ^ 0x5412) & 0x7FFF
  for i = 14; i >= 10; i = i - 1 {
    if ((v >> i) & 1) != 0 {
      v = v ^ (0x537 << (i - 10))
    }
  }
  v == 0
}

///|
/// Verify an 18-bit version word has zero BCH(18, 6) syndrome.
pub fn verify_version_bits(bits : Int32) -> Bool {
  let mut v = bits & 0x3FFFF
  for i = 17; i >= 12; i = i - 1 {
    if ((v >> i) & 1) != 0 {
      v = v ^ (0x1F25 << (i - 12))
    }
  }
  v == 0
}
