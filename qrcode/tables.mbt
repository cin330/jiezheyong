///|
/// Maximum QR version supported by this module.
pub const MaxVersion : Int32 = 10

///|
/// Error-correction block specification from ISO/IEC 18004 Table 9.
priv struct EcSpec {
  ec_per_block : Int32
  g1_blocks : Int32
  g1_data : Int32
  g2_blocks : Int32
  g2_data : Int32
}

///|
fn EcSpec::data_codewords(self : EcSpec) -> Int32 {
  self.g1_blocks * self.g1_data + self.g2_blocks * self.g2_data
}

///|
fn EcSpec::total_codewords(self : EcSpec) -> Int32 {
  self.g1_blocks * (self.g1_data + self.ec_per_block) +
  self.g2_blocks * (self.g2_data + self.ec_per_block)
}

///|
/// Return the maximum number of data codewords for `(version, ec_level)`.
pub fn data_codewords(version : Int32, level : EcLevel) -> Int32 raise QrError {
  ec_spec(version, level).data_codewords()
}

///|
/// Return the total number of codewords (data + EC) for `(version, ec_level)`.
pub fn total_codewords(version : Int32, level : EcLevel) -> Int32 raise QrError {
  ec_spec(version, level).total_codewords()
}

///|
/// Look up the ISO/IEC 18004 Table 9 block layout for `(version, ec_level)`.
fn ec_spec(version : Int32, level : EcLevel) -> EcSpec raise QrError {
  match (version, level) {
    // Version 1 (26 total codewords)
    (1, Low) =>
      { ec_per_block: 7, g1_blocks: 1, g1_data: 19, g2_blocks: 0, g2_data: 0, }
    (1, Medium) =>
      { ec_per_block: 10, g1_blocks: 1, g1_data: 16, g2_blocks: 0, g2_data: 0, }
    (1, Quartile) =>
      { ec_per_block: 13, g1_blocks: 1, g1_data: 13, g2_blocks: 0, g2_data: 0, }
    (1, High) =>
      { ec_per_block: 17, g1_blocks: 1, g1_data: 9, g2_blocks: 0, g2_data: 0, }
    // Version 2 (44 total codewords)
    (2, Low) =>
      { ec_per_block: 10, g1_blocks: 1, g1_data: 34, g2_blocks: 0, g2_data: 0, }
    (2, Medium) =>
      { ec_per_block: 16, g1_blocks: 1, g1_data: 28, g2_blocks: 0, g2_data: 0, }
    (2, Quartile) =>
      { ec_per_block: 22, g1_blocks: 1, g1_data: 22, g2_blocks: 0, g2_data: 0, }
    (2, High) =>
      { ec_per_block: 28, g1_blocks: 1, g1_data: 16, g2_blocks: 0, g2_data: 0, }
    // Version 3 (70 total codewords)
    (3, Low) =>
      { ec_per_block: 15, g1_blocks: 1, g1_data: 55, g2_blocks: 0, g2_data: 0, }
    (3, Medium) =>
      { ec_per_block: 26, g1_blocks: 1, g1_data: 44, g2_blocks: 0, g2_data: 0, }
    (3, Quartile) =>
      { ec_per_block: 18, g1_blocks: 2, g1_data: 17, g2_blocks: 0, g2_data: 0, }
    (3, High) =>
      { ec_per_block: 22, g1_blocks: 2, g1_data: 13, g2_blocks: 0, g2_data: 0, }
    // Version 4 (100 total codewords)
    (4, Low) =>
      { ec_per_block: 20, g1_blocks: 1, g1_data: 80, g2_blocks: 0, g2_data: 0, }
    (4, Medium) =>
      { ec_per_block: 18, g1_blocks: 2, g1_data: 32, g2_blocks: 0, g2_data: 0, }
    (4, Quartile) =>
      { ec_per_block: 26, g1_blocks: 2, g1_data: 24, g2_blocks: 0, g2_data: 0, }
    (4, High) =>
      { ec_per_block: 16, g1_blocks: 4, g1_data: 9, g2_blocks: 0, g2_data: 0, }
    // Version 5 (134 total codewords)
    (5, Low) =>
      {
        ec_per_block: 26,
        g1_blocks: 1,
        g1_data: 108,
        g2_blocks: 0,
        g2_data: 0,
      }
    (5, Medium) =>
      { ec_per_block: 24, g1_blocks: 2, g1_data: 43, g2_blocks: 0, g2_data: 0, }
    (5, Quartile) =>
      {
        ec_per_block: 18,
        g1_blocks: 2,
        g1_data: 15,
        g2_blocks: 2,
        g2_data: 16,
      }
    (5, High) =>
      {
        ec_per_block: 22,
        g1_blocks: 2,
        g1_data: 11,
        g2_blocks: 2,
        g2_data: 12,
      }
    // Version 6 (172 total codewords)
    (6, Low) =>
      { ec_per_block: 18, g1_blocks: 2, g1_data: 68, g2_blocks: 0, g2_data: 0, }
    (6, Medium) =>
      { ec_per_block: 16, g1_blocks: 4, g1_data: 27, g2_blocks: 0, g2_data: 0, }
    (6, Quartile) =>
      { ec_per_block: 24, g1_blocks: 4, g1_data: 19, g2_blocks: 0, g2_data: 0, }
    (6, High) =>
      { ec_per_block: 28, g1_blocks: 4, g1_data: 15, g2_blocks: 0, g2_data: 0, }
    // Version 7 (196 total codewords)
    (7, Low) =>
      { ec_per_block: 20, g1_blocks: 2, g1_data: 78, g2_blocks: 0, g2_data: 0, }
    (7, Medium) =>
      { ec_per_block: 18, g1_blocks: 4, g1_data: 31, g2_blocks: 0, g2_data: 0, }
    (7, Quartile) =>
      {
        ec_per_block: 18,
        g1_blocks: 2,
        g1_data: 14,
        g2_blocks: 4,
        g2_data: 15,
      }
    (7, High) =>
      {
        ec_per_block: 26,
        g1_blocks: 4,
        g1_data: 13,
        g2_blocks: 1,
        g2_data: 14,
      }
    // Version 8 (242 total codewords)
    (8, Low) =>
      { ec_per_block: 24, g1_blocks: 2, g1_data: 97, g2_blocks: 0, g2_data: 0, }
    (8, Medium) =>
      {
        ec_per_block: 22,
        g1_blocks: 2,
        g1_data: 38,
        g2_blocks: 2,
        g2_data: 39,
      }
    (8, Quartile) =>
      {
        ec_per_block: 22,
        g1_blocks: 4,
        g1_data: 18,
        g2_blocks: 2,
        g2_data: 19,
      }
    (8, High) =>
      {
        ec_per_block: 26,
        g1_blocks: 4,
        g1_data: 14,
        g2_blocks: 2,
        g2_data: 15,
      }
    // Version 9 (292 total codewords)
    (9, Low) =>
      {
        ec_per_block: 30,
        g1_blocks: 2,
        g1_data: 116,
        g2_blocks: 0,
        g2_data: 0,
      }
    (9, Medium) =>
      {
        ec_per_block: 22,
        g1_blocks: 3,
        g1_data: 36,
        g2_blocks: 2,
        g2_data: 37,
      }
    (9, Quartile) =>
      {
        ec_per_block: 20,
        g1_blocks: 4,
        g1_data: 16,
        g2_blocks: 4,
        g2_data: 17,
      }
    (9, High) =>
      {
        ec_per_block: 24,
        g1_blocks: 4,
        g1_data: 12,
        g2_blocks: 4,
        g2_data: 13,
      }
    // Version 10 (346 total codewords)
    (10, Low) =>
      {
        ec_per_block: 18,
        g1_blocks: 2,
        g1_data: 68,
        g2_blocks: 2,
        g2_data: 69,
      }
    (10, Medium) =>
      {
        ec_per_block: 26,
        g1_blocks: 4,
        g1_data: 43,
        g2_blocks: 1,
        g2_data: 44,
      }
    (10, Quartile) =>
      {
        ec_per_block: 24,
        g1_blocks: 6,
        g1_data: 19,
        g2_blocks: 2,
        g2_data: 20,
      }
    (10, High) =>
      {
        ec_per_block: 28,
        g1_blocks: 6,
        g1_data: 15,
        g2_blocks: 2,
        g2_data: 16,
      }
    _ => raise InvalidVersion(version)
  }
}

///|
/// Return alignment pattern center coordinates for `version` (ISO/IEC 18004 Annex E).
fn alignment_centers(version : Int32) -> Array[Int32] {
  match version {
    1 => []
    2 => [6, 18]
    3 => [6, 22]
    4 => [6, 26]
    5 => [6, 30]
    6 => [6, 34]
    7 => [6, 22, 38]
    8 => [6, 24, 42]
    9 => [6, 26, 46]
    10 => [6, 28, 50]
    _ => []
  }
}

///|
/// Return the character count indicator bit width for `(version, mode)`.
fn count_bits(version : Int32, mode : Mode) -> Int32 {
  if version <= 9 {
    match mode {
      Numeric => 10
      Alphanumeric => 9
      Byte => 8
    }
  } else {
    match mode {
      Numeric => 12
      Alphanumeric => 11
      Byte => 16
    }
  }
}

///|
/// Return the 4-bit mode indicator per ISO/IEC 18004 Table 2.
fn mode_indicator(mode : Mode) -> Int32 {
  match mode {
    Numeric => 0b0001
    Alphanumeric => 0b0010
    Byte => 0b0100
  }
}

///|
/// Map a character to its ISO/IEC 18004 Alphanumeric value (`0..=44`), or `None`.
fn alphanumeric_value(c : Char) -> Int32? {
  if c >= '0' && c <= '9' {
    Some(c.to_int() - '0'.to_int())
  } else if c >= 'A' && c <= 'Z' {
    Some(10 + c.to_int() - 'A'.to_int())
  } else {
    match c {
      ' ' => Some(36)
      '$' => Some(37)
      '%' => Some(38)
      '*' => Some(39)
      '+' => Some(40)
      '-' => Some(41)
      '.' => Some(42)
      '/' => Some(43)
      ':' => Some(44)
      _ => None
    }
  }
}

///|
/// Select the most compact QR encoding mode that can represent `text`.
pub fn detect_mode(text : String) -> Mode {
  if text.is_empty() {
    return Byte
  }
  let mut all_numeric = true
  let mut all_alnum = true
  for c in text {
    if !(c >= '0' && c <= '9') {
      all_numeric = false
    }
    if alphanumeric_value(c) is None {
      all_alnum = false
    }
  }
  if all_numeric {
    Numeric
  } else if all_alnum {
    Alphanumeric
  } else {
    Byte
  }
}
