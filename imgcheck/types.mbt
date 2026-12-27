///|
/// Supported image container format.
#derive(Eq, @debug.Debug, @json.ToJson)
pub(all) enum ImageFormat {
  Png
  Jpeg
}

///|
/// Return the canonical lowercase file extension (`"png"` or `"jpg"`).
pub fn ImageFormat::ext(self : ImageFormat) -> String {
  match self {
    Png => "png"
    Jpeg => "jpg"
  }
}

///|
/// Return the MIME content type for the image format.
pub fn ImageFormat::mime(self : ImageFormat) -> String {
  match self {
    Png => "image/png"
    Jpeg => "image/jpeg"
  }
}

///|
/// Color channel layout reported by PNG IHDR or JPEG SOF.
#derive(Eq, @debug.Debug, @json.ToJson)
pub(all) enum ColorModel {
  Grayscale
  Rgb
  Indexed
  GrayscaleAlpha
  Rgba
  YCbCr
  Cmyk
  Unknown(Int32)
}

///|
/// Safety limits protecting against oversized files and decompression pixel bombs.
#derive(Eq, @debug.Debug)
pub struct CheckLimits {
  max_bytes : Int32
  max_width : Int32
  max_height : Int32
  max_pixels : Int64
}

///|
/// Default safety limits: 10 MiB file size, 16384x16384 max dimension, 64M max pixels.
pub fn CheckLimits::default() -> CheckLimits {
  {
    max_bytes: 10485760,
    max_width: 16384,
    max_height: 16384,
    max_pixels: 64000000L,
  }
}

///|
/// Construct custom safety limits.
pub fn CheckLimits::new(
  max_bytes~ : Int32 = 10485760,
  max_width~ : Int32 = 16384,
  max_height~ : Int32 = 16384,
  max_pixels~ : Int64 = 64000000L,
) -> CheckLimits {
  { max_bytes, max_width, max_height, max_pixels, }
}

///|
/// Structural metadata extracted from a verified PNG or JPEG image.
#derive(Eq, @debug.Debug, @json.ToJson)
pub struct ImageInfo {
  format : ImageFormat
  width : Int32
  height : Int32
  display_width : Int32
  display_height : Int32
  bit_depth : Int32
  color_model : ColorModel
  has_alpha : Bool
  interlaced : Bool
  progressive : Bool
  orientation : Int32
  byte_size : Int32
  chunk_count : Int32
  dpi_x : Int32
  dpi_y : Int32
}

///|
/// Structural validation failures detected while inspecting an image.
#derive(Eq, @debug.Debug)
pub suberror ImageError {
  EmptyData
  TooLarge(Int32, Int32)
  UnknownSignature
  Truncated(String)
  BadCrc(String, UInt32, UInt32)
  InvalidHeader(String)
  MissingRequiredSection(String)
  TrailingData(Int32)
  InvalidDimensions(Int32, Int32)
  PixelBomb(Int32, Int32, Int64)
}

///|
/// Map an `ImageError` to an appropriate HTTP status code (`413` or `415`).
pub fn ImageError::http_status(self : ImageError) -> Int32 {
  match self {
    TooLarge(_, _) | PixelBomb(_, _, _) => 413
    _ => 415
  }
}

///|
/// Return a concise human-readable description of the error.
pub fn ImageError::summary(self : ImageError) -> String {
  match self {
    EmptyData => "图片为空"
    TooLarge(actual, limit) =>
      "图片大小 \{actual} 字节超过上限 \{limit} 字节"
    UnknownSignature => "不是有效的 PNG 或 JPEG 图片"
    Truncated(ctx) => "图片数据截断：\{ctx}"
    BadCrc(chunk, _, _) =>
      "PNG 块 \{chunk} 校验和错误，图片可能已损坏"
    InvalidHeader(msg) => "图片头信息无效：\{msg}"
    MissingRequiredSection(sec) => "缺少必需的图片结构：\{sec}"
    TrailingData(extra) =>
      "图片结束标记后存在 \{extra} 字节多余数据"
    InvalidDimensions(w, h) => "图片尺寸无效：\{w}x\{h}"
    PixelBomb(w, h, max_px) =>
      "图片分辨率 \{w}x\{h} 超过安全上限（\{max_px} 像素）"
  }
}

///|
fn read_u16_be(data : BytesView, pos : Int32) -> Int32 {
  (data[pos].to_int() << 8) | data[pos + 1].to_int()
}

///|
fn read_u16_le(data : BytesView, pos : Int32) -> Int32 {
  data[pos].to_int() | (data[pos + 1].to_int() << 8)
}

///|
fn read_u32_be(data : BytesView, pos : Int32) -> UInt32 {
  (data[pos].to_uint() << 24) |
  (data[pos + 1].to_uint() << 16) |
  (data[pos + 2].to_uint() << 8) |
  data[pos + 3].to_uint()
}

///|
fn read_u32_le(data : BytesView, pos : Int32) -> UInt32 {
  data[pos].to_uint() |
  (data[pos + 1].to_uint() << 8) |
  (data[pos + 2].to_uint() << 16) |
  (data[pos + 3].to_uint() << 24)
}

///|
fn check_dimensions(
  w : Int32,
  h : Int32,
  limits : CheckLimits,
) -> Unit raise ImageError {
  guard w > 0 && h > 0 else { raise InvalidDimensions(w, h) }
  let pixels = w.to_int64() * h.to_int64()
  guard w <= limits.max_width &&
    h <= limits.max_height &&
    pixels <= limits.max_pixels else {
    raise PixelBomb(w, h, limits.max_pixels)
  }
}
