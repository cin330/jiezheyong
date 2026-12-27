///|
/// ISO/IEC 18004 error correction level.
#derive(Eq, @debug.Debug)
pub(all) enum EcLevel {
  /// ~7% error recovery capacity.
  Low
  /// ~15% error recovery capacity (recommended default for LAN URLs).
  Medium
  /// ~25% error recovery capacity.
  Quartile
  /// ~30% error recovery capacity.
  High
}

///|
/// QR encoding mode selected for the payload.
#derive(Eq, @debug.Debug)
pub(all) enum Mode {
  /// Digits 0-9 only (10 bits per 3 digits).
  Numeric
  /// Digits, uppercase A-Z, and ` $%*+-./:` (11 bits per 2 chars).
  Alphanumeric
  /// Arbitrary UTF-8 bytes (8 bits per byte).
  Byte
}

///|
/// Errors raised during QR code construction.
#derive(Eq, @debug.Debug)
pub suberror QrError {
  /// Input payload exceeds the maximum Version 10 capacity at the requested EC level.
  PayloadTooLarge(Int32, Int32)
  /// Requested version is outside the supported range `1..=10`.
  InvalidVersion(Int32)
  /// Requested mask pattern is outside `0..=7`.
  InvalidMask(Int32)
  /// Matrix failed internal structural or BCH verification.
  MalformedMatrix(String)
}

///|
/// A fully encoded QR Code symbol matrix.
pub struct QrCode {
  version : Int32
  size : Int32
  ec_level : EcLevel
  mode : Mode
  mask : Int32
  penalty : Int32
  modules : FixedArray[Bool]
}

///|
/// Return the QR version (`1..=10`).
pub fn QrCode::version(self : QrCode) -> Int32 {
  self.version
}

///|
/// Return the module width/height (`17 + 4 * version`).
pub fn QrCode::size(self : QrCode) -> Int32 {
  self.size
}

///|
/// Return the error correction level used.
pub fn QrCode::ec_level(self : QrCode) -> EcLevel {
  self.ec_level
}

///|
/// Return the encoding mode chosen for the payload.
pub fn QrCode::mode(self : QrCode) -> Mode {
  self.mode
}

///|
/// Return the selected ISO mask pattern index (`0..=7`).
pub fn QrCode::mask(self : QrCode) -> Int32 {
  self.mask
}

///|
/// Return the ISO/IEC 18004 penalty score of the selected mask.
pub fn QrCode::penalty(self : QrCode) -> Int32 {
  self.penalty
}

///|
/// Query whether module `(x, y)` is dark (`true`) or light (`false`).
///
/// Out-of-bounds coordinates return `false` (quiet zone).
pub fn QrCode::get(self : QrCode, x : Int32, y : Int32) -> Bool {
  if x < 0 || y < 0 || x >= self.size || y >= self.size {
    false
  } else {
    self.modules[y * self.size + x]
  }
}

///|
/// Return the count of dark modules in the symbol (excluding quiet zone).
pub fn QrCode::dark_count(self : QrCode) -> Int32 {
  let mut count = 0
  for m in self.modules {
    if m {
      count += 1
    }
  }
  count
}
